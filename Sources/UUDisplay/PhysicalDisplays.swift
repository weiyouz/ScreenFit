import CoreGraphics
import Darwin
import Foundation

enum PhysicalDisplays {
    private typealias HW = DisplayHardware
    static var available: Bool { HW.available }
    static func active(_ id: CGDirectDisplayID) -> Bool { HW.active(id) }
    private static let marker = ConfigStore.dir.appendingPathComponent("display-recovery.json")
    private static let session = ConfigStore.dir.appendingPathComponent("session.json")
    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    static var hasPending: Bool { exists(marker) || exists(LegacyDisplay.marker) }
    static var hasSession: Bool { exists(session) }
    static var hasUsableDesktop: Bool {
        HW.online().contains { id in
            active(id) && HW.snapshot(id).map { $0.kind != .other } == true
        }
    }

    private static func read(_ file: URL) -> NativeLayout? {
        guard let data = try? Data(contentsOf: file),
            let record = try? JSONDecoder().decode(NativeLayout.self, from: data),
            record.valid
        else { return nil }
        return record
    }
    static var pending: NativeLayout? {
        if exists(marker) {
            guard !exists(LegacyDisplay.marker), let record = read(marker), record.canSuspend else { return nil }
            return record
        }
        return LegacyDisplay.read()
    }
    static var saved: NativeLayout? { read(session) }

    // 捕获的布局与关屏凭据分开保存。未真正发起切离时，只允许还原屏幕排列。
    static func begin() -> NativeLayout? {
        guard !hasPending, !hasSession else { return nil }
        let ids = HW.online()
        let screens = ids.compactMap(HW.snapshot).sorted { $0.isPrimary && !$1.isPrimary }
        let layout = NativeLayout(nonce: UUID().uuidString, screens: screens)
        guard layout.valid, screens.count == ids.count, screens.first?.id == HW.main,
            ids.allSatisfy(active), layout.ids == Set(HW.online())
        else { return nil }
        do {
            try ConfigStore.write(layout, to: session)
            guard saved == layout else { return nil }
        } catch {
            Log.info("无法保存原屏布局，保留原屏")
            return nil
        }
        return layout
    }

    static func unchanged(_ layout: NativeLayout, excluding owned: Set<CGDirectDisplayID>) -> Bool {
        guard Set(HW.online()) == layout.ids.union(owned) else { return false }
        return layout.screens.allSatisfy { screen in
            active(screen.id) && screen.key.matches(HW.identity(screen.id))
        }
    }

    // 主程序、看门狗和命令行恢复可能同时运行。避免重复配置相同的硬件。
    private static func exclusive<T>(_ fallback: T, _ body: () -> T) -> T {
        let path = ConfigStore.dir.appendingPathComponent("recovery.lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return fallback }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return fallback }
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    static func disable(
        _ layout: NativeLayout, whileUsing screen: CGDirectDisplayID, config: DeviceConfig,
        source: CGDirectDisplayID
    ) -> CGError {
        exclusive(.failure) {
            func ready() -> Bool {
                guard layout.canSuspend, layout.ids.contains(source), !layout.ids.contains(screen),
                    saved == layout, HW.isTarget(screen, config: config), unchanged(layout, excluding: [screen])
                else { return false }
                return layout.screens.allSatisfy { old in
                    guard let now = HW.snapshot(old.id) else { return false }
                    return now.kind == old.kind && old.mode.matches(now.mode) && old.key.matches(now.key)
                }
            }
            guard available, !hasPending, ready() else { return .invalidOperation }
            do { try ConfigStore.write(layout, to: marker) } catch {
                Log.info("无法保存恢复信息，保留原屏")
                return .failure
            }
            guard pending == layout, ready() else { return .invalidOperation }
            let result = HW.change(layout.screens, on: false)
            if result != .success {
                Log.info("切离原屏失败，系统返回值 \(result.rawValue)")
                _ = recoverLocked(reason: "切离失败")
            }
            return result
        }
    }

    @discardableResult
    static func restore(reason: String) -> Bool {
        exclusive(false) { recoverLocked(reason: reason) }
    }

    private static func recoverLocked(reason: String) -> Bool {
        guard hasPending else { return true }
        guard let ticket = pending else {
            Log.info("恢复记录无法校验，保留原屏和记录")
            return false
        }
        let file = exists(marker) ? marker : LegacyDisplay.marker
        func liveID(_ panel: NativeScreen) -> CGDirectDisplayID? {
            guard let id = HW.resolve(panel.key), active(id), HW.online().contains(id) else { return nil }
            return id
        }
        func missing() -> [NativeScreen] { ticket.screens.filter { liveID($0) == nil } }
        func waitForOutput(_ seconds: Double) {
            let end = ProcessInfo.processInfo.systemUptime + seconds
            while !missing().isEmpty && ProcessInfo.processInfo.systemUptime < end {
                Thread.sleep(forTimeInterval: 0.12)
            }
        }

        // 先启用硬件，等待系统完成热插拔，再处理仍停在独立输出模式的屏幕。
        for desktop in [false, true] {
            let targets = missing().filter { item in
                guard let id = HW.resolve(item.key) else { return false }
                return HW.canEnable(id)
            }
            guard !targets.isEmpty, pending == ticket else { break }
            let result = HW.change(targets, on: true, desktop: desktop)
            if result != .success {
                Log.info("恢复原屏遇到系统返回值 \(result.rawValue)")
                // 一块显示器拒绝事务时，仍尝试唤回其余记录中的屏幕。
                if targets.count > 1 {
                    for target in targets where liveID(target) == nil && pending == ticket {
                        _ = HW.change([target], on: true, desktop: desktop)
                    }
                }
            }
            waitForOutput(desktop ? 3.0 : 1.8)
        }
        var restored = Set<CGDirectDisplayID>()
        for item in ticket.screens {
            guard let id = liveID(item), restored.insert(id).inserted, pending == ticket else { continue }
            if !HW.restoreMode(item, id: id) { Log.info("原屏模式不可用，保留系统选择的显示模式") }
        }
        guard restored.count == ticket.screens.count, missing().isEmpty, pending == ticket else {
            Log.info("仍未检测到全部原屏，保留恢复记录和临时屏")
            return false
        }
        do { try FileManager.default.removeItem(at: file) } catch {
            Log.info("原屏已在线，待清理恢复记录")
            return false
        }
        Log.info("已恢复原屏（\(reason)）· \(ticket.title)")
        return true
    }

    // 仅在移除虚拟屏之后还原主屏和坐标。多插或少插一块时，保留用户当前布局。
    static func restoreLayout() -> CGError {
        exclusive(.failure) {
            guard !hasPending else { return .invalidOperation }
            guard hasSession else { return .success }
            guard let layout = saved else {
                if let data = try? Data(contentsOf: session), LegacyDisplay.wasSingleDisplay(data) {
                    try? FileManager.default.removeItem(at: session)
                    return .success
                }
                Log.info("原屏布局记录无法校验，未调整位置")
                return .failure
            }
            var targets = [CGDirectDisplayID: NativeScreen]()
            for panel in layout.screens {
                guard let id = HW.resolve(panel.key), active(id), targets[id] == nil else { continue }
                targets[id] = panel
            }
            guard layout.canSuspend, targets.count == layout.screens.count, Set(HW.online()) == Set(targets.keys)
            else {
                Log.info("显示器组合已变化，保留当前布局")
                if saved == layout { try? FileManager.default.removeItem(at: session) }
                return .success
            }
            let result = HW.position(targets)
            if result == .success, saved == layout {
                try? FileManager.default.removeItem(at: session)
                Log.info("已还原显示器布局")
            } else {
                Log.info("未能还原显示器布局，保留记录")
            }
            return result
        }
    }
}
