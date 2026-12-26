// 虚拟屏与物理屏的显示拓扑管理：目标状态 + 逐步收敛
// 调用方只声明「应该是什么样」（desired），执行器一次只做一步拓扑变化，每步之后等待系统稳定再做下一步。
// 原因（实测）：重新启用物理屏的热插拔事件尚未处理完时又新建虚拟屏，applySettings 失败，
//              随后 WindowServer 在 GenerateModeListForDisplay 中 abort，系统注销重启。
//      另：虚拟屏创建后约 1 秒、尚未完全上线时就释放，会让 WindowServer 显示配置卡死（所有事务 10 秒超时，
//      需重启恢复），因此释放前必须已上线且存活 ≥ 2.5 秒；一旦检测到超时即进入保护状态，不再做拓扑变化。
// 其他要点：虚拟屏只给一个模式且不改；GUI 主线程不能调 CGCompleteDisplayConfiguration（放 cgQueue）；
//          物理屏是否被禁用以磁盘记录为准（看门狗可能在别的进程里已恢复）。
import CGVirtualDisplayBridge
import CoreGraphics
import Foundation

final class DisplayManager {
    static let vendorID: UInt32 = 0x5555
    static let productID: UInt32 = 0xA104

    // 目标状态
    private var desired: DeviceConfig?
    private var shutdownCompletion: (() -> Void)?
    /// 是否应禁用物理屏（由 Coordinator 按设置与看门狗状态决定）
    var shouldDisablePhysical: () -> Bool = { false }
    var captureSource: () -> CGDirectDisplayID? = { nil }
    var onSelect: ((CGDirectDisplayID) -> Void)?
    private var attempted = false
    var screenID: CGDirectDisplayID? { vd?.displayID }
    var preparing: Bool { busy || recovering || desired != nil && vd == nil }
    var hasSession: Bool {
        desired != nil || vd != nil || !retiring.isEmpty || physicalOff || originals != nil || restoringLayout
    }
    var idle: Bool { !busy && !hasSession && !recovering }
    var blocked: Bool { failedCfg != nil || wedged }
    /// 用户手动恢复后，本次连接内不再禁用
    private var physicalOverride = false

    // 实际状态
    private var vd: CGVirtualDisplay?
    private(set) var current: DeviceConfig?
    private var mainSet = false
    /// 换设备时的旧屏，等新屏成为主屏后释放
    private var retiring: [CGVirtualDisplay] = []
    /// 配置失败的虚拟屏，稳定后再释放（立即释放曾触发 WindowServer 崩溃）
    private var broken: [CGVirtualDisplay] = []
    /// 同一配置创建失败后不再重试，直到目标变化
    private var failedCfg: DeviceConfig?
    private(set) var originals: NativeLayout?
    private var restoringLayout = false
    private var layoutRetries = 0
    // 检测会话中插拔或镜像变化。属于本次交接的两块虚拟屏除外。
    var topologyChanged: Bool {
        guard !busy, !recovering, let target = screenID, let originals, desired != nil else { return false }
        let owned = Set(retiring.map(\.displayID)).union([target])
        if physicalOff { return Set(Self.onlineDisplays()) != owned || !PhysicalDisplays.active(target) }
        return !PhysicalDisplays.unchanged(originals, excluding: owned)
    }

    // 执行器
    private var busy = false
    /// 启动时先把残留状态恢复干净，期间忽略目标设备
    private var recovering = false
    private var waitOnlineTries = 0
    private var bornAt: [CGDirectDisplayID: Date] = [:]
    private var releaseWaitStart: Date?
    private var oldMainWait = 0
    private(set) var waitingForDesktop = false
    private var restoreFailures = 0
    /// WindowServer 显示配置无响应（事务超时）：停止建屏/删屏/改布局
    private(set) var wedged = false
    static let minLifetime: TimeInterval = 2.5
    private let cgQueue = DispatchQueue(label: "uudisplay.display-config")

    var isActive: Bool { vd != nil }
    var physicalOff: Bool { PhysicalDisplays.hasPending }

    static func onlineDisplays() -> [CGDirectDisplayID] { DisplayHardware.online() }
    static func isVirtual(_ id: CGDirectDisplayID) -> Bool { DisplayHardware.companion(id) }

    private static func same(_ a: DeviceConfig?, _ b: DeviceConfig?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.sameScreen(as: b)
    }

    /// 已是同规格虚拟屏则不动
    func matches(_ cfg: DeviceConfig) -> Bool { DisplayManager.same(desired, cfg) && vd != nil }

    // MARK: - 对外接口：只改目标状态

    @discardableResult
    func create(_ cfg: DeviceConfig) -> Bool {
        if originals == nil {
            guard idle, let layout = PhysicalDisplays.begin() else { return false }
            originals = layout
            restoringLayout = true
            layoutRetries = 0
        }
        if !DisplayManager.same(desired, cfg) {
            failedCfg = nil
            attempted = false
        }
        if desired == nil {
            attempted = false
            physicalOverride = false
        }
        desired = cfg
        kick()
        return true
    }

    func remove(completion: (() -> Void)? = nil) {
        desired = nil
        failedCfg = nil
        physicalOverride = false
        if let completion { shutdownCompletion = completion }
        kick()
    }

    func check() {
        guard !busy, !wedged, desired != nil, vd != nil, !recovering else { return }
        if physicalOff || !attempted && shouldDisablePhysical() { kick() }
    }
    func retrySelection() {
        attempted = false
        physicalOverride = false
        kick()
    }

    /// 快捷键 / 菜单 / 关闭开关：立即恢复物理屏，虚拟屏保留
    func restorePhysicalNow(override: Bool = true) {
        if override { physicalOverride = true }
        kick()
    }

    /// 启动时：读回上次未收尾的布局记录；残留的物理屏禁用记录由执行器按「目标=无」自动恢复
    func recoverIfNeeded() {
        originals = PhysicalDisplays.saved
        restoringLayout = PhysicalDisplays.hasSession
        if restoringLayout || physicalOff {
            Log.info("发现上次异常退出的残留状态，先恢复物理屏与显示器布局")
            recovering = true
        }
        kick()
    }

    // MARK: - 执行器

    private func kick() {
        guard !busy else { return }
        step()
    }

    /// 完成一步后等待 settle 秒再评估下一步
    private func finish(settle: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
            guard let self else { return }
            self.busy = false
            self.step()
        }
    }

    /// 在 cgQueue 执行配置事务，回到主线程后进入稳定等待；事务超时则进入保护状态
    private func runCG(for requested: DeviceConfig, settle: TimeInterval, _ work: @escaping () -> CGError) {
        busy = true
        cgQueue.async {
            let err = work()
            DispatchQueue.main.async {
                if err == .cannotComplete || err.rawValue == 1014 { self.enterWedged(err) }
                if err != .success, Self.same(self.desired, requested) {
                    self.failedCfg = requested
                    self.desired = nil
                }
                self.finish(settle: settle)
            }
        }
    }

    // 断开 HDMI 等硬件故障时逐步放慢重试，始终保留最后一块屏。
    private func restoreOriginal(_ reason: String, settle: TimeInterval = 1.5) {
        busy = true
        cgQueue.async {
            let ok = PhysicalDisplays.restore(reason: reason)
            DispatchQueue.main.async {
                self.waitingForDesktop = !ok
                self.restoreFailures = ok ? 0 : min(5, self.restoreFailures + 1)
                self.finish(settle: ok ? settle : min(25, pow(2.0, Double(self.restoreFailures))))
            }
        }
    }

    private func enterWedged(_ err: CGError) {
        guard !wedged else { return }
        wedged = true
        Log.info("⛔️ WindowServer 显示配置无响应（CGError=\(err.rawValue)），停止一切显示操作；请注销或重启 Mac 恢复")
    }

    /// 释放前确认每块屏已上线且存活足够久；最多等 8 秒
    private func readyToRelease(_ displays: [CGVirtualDisplay]) -> Bool {
        let online = Set(DisplayManager.onlineDisplays())
        let young = displays.contains { d in
            !online.contains(d.displayID)
                || Date().timeIntervalSince(bornAt[d.displayID] ?? .distantPast) < DisplayManager.minLifetime
        }
        guard young else {
            releaseWaitStart = nil
            return true
        }
        let start = releaseWaitStart ?? Date()
        releaseWaitStart = start
        if Date().timeIntervalSince(start) > 8 {
            releaseWaitStart = nil
            return true
        }
        return false
    }

    private func step() {
        guard !busy else { return }
        if wedged {
            // 保护状态：只尝试恢复物理屏，其余全部停止
            if physicalOff {
                return restoreOriginal("保护状态", settle: 4)
            }
            if let done = shutdownCompletion {
                shutdownCompletion = nil
                done()
            }
            return
        }

        // 1. 配置失败的屏：稳定后释放
        if !broken.isEmpty {
            guard readyToRelease(broken) else {
                busy = true
                return finish(settle: 0.5)
            }
            busy = true
            release(&broken)
            return finish(settle: 1.5)
        }

        guard let want = recovering ? nil : desired else {
            // 目标=无：恢复物理屏 → 释放虚拟屏 → 还原布局
            // 缺屏时保留凭据。用户主动退出且已有物理桌面可用时，允许退出，由保护进程继续尝试。
            let leavingWithRecord =
                physicalOff && shutdownCompletion != nil && restoreFailures > 0
                && ((vd == nil && retiring.isEmpty) || PhysicalDisplays.hasUsableDesktop)
            if physicalOff && !leavingWithRecord {
                return restoreOriginal("远程结束")
            }
            if vd != nil || !retiring.isEmpty {
                guard PhysicalDisplays.hasUsableDesktop else {
                    if !waitingForDesktop { Log.info("等待可用原屏，暂时保留最后一块临时屏") }
                    waitingForDesktop = true
                    busy = true
                    return finish(settle: 1.5)
                }
                waitingForDesktop = false
                guard readyToRelease(retiring + [vd].compactMap { $0 }) else {
                    busy = true
                    return finish(settle: 0.5)
                }
                busy = true
                var all = retiring + [vd].compactMap { $0 }
                retiring = []
                vd = nil
                current = nil
                mainSet = false
                release(&all)
                return finish(settle: 1.5)
            }
            if restoringLayout && !leavingWithRecord {
                busy = true
                cgQueue.async {
                    let result = PhysicalDisplays.restoreLayout()
                    DispatchQueue.main.async {
                        self.layoutRetries += 1
                        if result == .success || self.layoutRetries >= 3 {
                            self.originals = nil
                            self.restoringLayout = false
                        }
                        if result == .cannotComplete || result.rawValue == 1014 { self.enterWedged(result) }
                        self.finish(settle: 0.5)
                    }
                }
                return
            }
            if recovering {
                recovering = false
                Log.info("残留状态已恢复")
                if desired != nil { return step() }
            }
            if let done = shutdownCompletion {
                shutdownCompletion = nil
                done()
            }
            return
        }

        // 目标=某设备的虚拟屏
        if vd == nil || !DisplayManager.same(current, want) {
            guard !DisplayManager.same(failedCfg, want) else { return }
            busy = true
            if let old = vd { retiring.append(old) }
            vd = nil
            current = nil
            mainSet = false
            waitOnlineTries = 0
            oldMainWait = 0
            if !createDisplay(want) {
                failedCfg = want
                desired = nil
                Log.info("虚拟屏创建失败，回到原屏")
            }
            return finish(settle: 1.0)
        }

        let wantOff = !physicalOverride && shouldDisablePhysical()
        let promote = wantOff || physicalOff
        if !mainSet, let id = vd?.displayID {
            let online = DisplayManager.onlineDisplays()
            guard online.contains(id) else {
                waitOnlineTries += 1
                if waitOnlineTries > 20 {
                    Log.info("虚拟屏未按时上线，恢复原屏")
                    failedCfg = want
                    desired = nil
                }
                busy = true
                return finish(settle: 0.25)
            }
            if promote {
                let owned = Set(retiring.map(\.displayID)).union([id])
                guard let originals,
                    physicalOff ? Set(online) == owned : PhysicalDisplays.unchanged(originals, excluding: owned)
                else {
                    Log.info("显示器组合已变化，停止切换")
                    desired = nil
                    failedCfg = want
                    return step()
                }
                mainSet = true
                return runCG(for: want, settle: 0.5) {
                    let err = DisplayHardware.promote(id, among: online)
                    Log.info(err == .success ? "✅ 虚拟屏已设为主屏" : "⚠️ 设主屏失败 CGError=\(err.rawValue)")
                    return err
                }
            }
        }

        if promote, mainSet, let id = vd?.displayID, !DisplayHardware.isTarget(id, config: want) {
            oldMainWait += 1
            if oldMainWait >= 8 {
                Log.info("新设备的显示模式未就绪，恢复原屏")
                failedCfg = want
                desired = nil
            }
            busy = true
            return finish(settle: 0.5)
        }
        if !retiring.isEmpty {
            // 交接时即使原屏已临时关闭，也要先核实新屏可用，再释放仍在传输的旧屏。
            guard let targetID = vd?.displayID, PhysicalDisplays.active(targetID),
                !promote || CGMainDisplayID() == targetID, let mode = CGDisplayCopyDisplayMode(targetID),
                want.isExactMode(mode)
            else {
                oldMainWait += 1
                if oldMainWait >= 8 {
                    Log.info("新设备的显示模式未就绪，恢复原屏")
                    failedCfg = want
                    desired = nil
                }
                busy = true
                return finish(settle: 0.5)
            }
            guard readyToRelease(retiring) else {
                busy = true
                return finish(settle: 0.5)
            }
            busy = true
            release(&retiring)
            return finish(settle: 1.5)
        }

        if !wantOff, physicalOff {
            mainSet = false
            return restoreOriginal("保护性恢复")
        }
        guard wantOff, !physicalOff, !attempted, let id = vd?.displayID, let config = current,
            CGMainDisplayID() == id, PhysicalDisplays.active(id),
            let m = CGDisplayCopyDisplayMode(id), config.isExactMode(m)
        else { return }
        guard let originals, let source = captureSource(), originals.ids.contains(source),
            PhysicalDisplays.unchanged(originals, excluding: [id])
        else { return }
        if Date().timeIntervalSince(bornAt[id] ?? .distantPast) < 2.6 {
            busy = true
            return finish(settle: 0.35)
        }
        attempted = true
        onSelect?(id)
        return runCG(for: want, settle: 1.6) {
            guard self.captureSource() == source else { return .invalidOperation }
            let rc = PhysicalDisplays.disable(originals, whileUsing: id, config: config, source: source)
            Log.info(rc == .success ? "临时切离原屏，目标屏 #\(id)" : "保留原屏，系统结果 \(rc.rawValue)")
            return rc
        }
    }

    // MARK: - 单步操作

    private func createDisplay(_ cfg: DeviceConfig) -> Bool {
        let w = cfg.width
        let h = cfg.height
        let desc = CGVirtualDisplayDescriptor()
        desc.name = "ScreenFit · \(cfg.name)"  // 显示在 UU 的多显示屏列表、系统显示器设置中
        desc.queue = DispatchQueue.main
        desc.maxPixelsWide = UInt32(w)
        desc.maxPixelsHigh = UInt32(h)
        desc.sizeInMillimeters = CGSize(width: Double(w) / 220 * 25.4, height: Double(h) / 220 * 25.4)
        desc.vendorID = DisplayManager.vendorID
        desc.productID = DisplayManager.productID
        // 每次随机序列号：与残留虚拟屏同序列号时 CGVirtualDisplay 会返回 nil
        desc.serialNum = UInt32.random(in: 1...0xFFFF_FFF0)

        let created: CGVirtualDisplay? = autoreleasepool { CGVirtualDisplay(descriptor: desc) }
        guard let display = created else {
            Log.info("❌ 创建虚拟屏失败（CGVirtualDisplay 返回 nil）")
            return false
        }
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = cfg.hiDPI
        let mw = cfg.hiDPI ? w / 2 : w
        let mh = cfg.hiDPI ? h / 2 : h
        guard let mode = CGVirtualDisplayMode(width: UInt(mw), height: UInt(mh), refreshRate: 60) else {
            bornAt[display.displayID] = Date()
            broken.append(display)
            return false
        }
        settings.modes = [mode]
        guard autoreleasepool(invoking: { display.apply(settings) }) else {
            Log.info("❌ 虚拟屏 applySettings 失败，稳定后释放")
            bornAt[display.displayID] = Date()
            broken.append(display)
            return false
        }
        vd = display
        current = cfg
        bornAt[display.displayID] = Date()
        Log.info("✅ 已创建虚拟屏 #\(display.displayID) \(cfg.name) \(cfg.sizeLabel)")
        return true
    }

    private func release(_ displays: inout [CGVirtualDisplay]) {
        guard !displays.isEmpty else { return }
        let ids = displays.map { "#\($0.displayID)" }.joined(separator: " ")
        for d in displays { bornAt.removeValue(forKey: d.displayID) }
        autoreleasepool { displays.removeAll() }
        Log.info("已移除虚拟屏 \(ids)")
    }
}
