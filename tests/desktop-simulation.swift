import CoreGraphics
// 在内存中模拟屏幕、视频流和控制端。不运行 CGVirtualDisplay、显示配置 API 或辅助功能操作。
import Foundation

enum Fake {
    static var panels = [UInt32(1): makePanel(1, .builtIn, "内建屏")]
    static var mirrored = Set<UInt32>()
    static var independent = Set<UInt32>()
    static var suspended = Set<UInt32>()
    static var enabledIDs = [UInt32]()
    static var rejectMain = false, rejectOff = false, overlapping = false
    static var layout: [UInt32: CGPoint] = [1: .zero]
    static var video: UInt32? = 1
    static var ready = true
    static var label: Presence = .identified("Pad A")
    static var previousRunning = true
    static var lastID: UInt32 = 9
    static var sizes: [UInt32: CGSize] = [:]
    static var offEvents = 0, restored = 0, released = 0
    static var switchVideo = true
    static var trusted = false
    static var failApply = false
    static func verify(_ test: Bool, _ message: String) {
        if !test {
            print("失败", message)
            exit(1)
        }
    }
}

final class ConfigStore {
    static let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    static let shared = ConfigStore()
    var loadFailure = false
    var config = AppConfig(
        devices: [
            DeviceConfig(name: "Pad A", kind: .tablet, width: 2880, height: 1800),
            DeviceConfig(name: "Pad B", kind: .tablet, width: 3008, height: 2008),
            DeviceConfig(name: "Pad C", kind: .tablet, width: 3008, height: 2008),
        ], autoSelect: true)
    var failWrite = false
    func save(_ next: AppConfig) throws {
        if failWrite { throw CocoaError(.fileWriteUnknown) }
        config = next
    }
    static func write<T: Encodable>(_ data: T, to url: URL) throws {
        precondition(url.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }
}
enum Log {
    static func info(_ text: String) {
        if ProcessInfo.processInfo.environment["VERBOSE"] == "1" { print(text) }
    }
}
struct FakeApplication {
    var isTerminated: Bool { false }
    static func runningApplications(withBundleIdentifier: String) -> [FakeApplication] {
        Fake.previousRunning ? [FakeApplication()] : []
    }
}
enum UUReader { static var isTrusted: Bool { Fake.trusted } }
final class UUMonitor {
    func poll(now: Double, expand: Bool, video: Bool, result: @escaping (Presence) -> Void) { result(Fake.label) }
    func reset() {}
}
final class Watchdog {
    var ready: Bool { Fake.ready }
    func tick() {}
    func stop() {}
}
final class CaptureReader {
    struct State {
        var display: UInt32? { Fake.video }
        var singleDisplay: UInt32? { Fake.overlapping ? nil : Fake.video }
    }
    var current: State { State() }
    var ready: Bool { true }
    func ensureRunning() {}
    func stop() {}
}
final class FakeVirtualDisplayDescriptor {
    var name = ""
    var queue = DispatchQueue.main
    var maxPixelsWide: UInt32 = 0, maxPixelsHigh: UInt32 = 0, vendorID: UInt32 = 0, productID: UInt32 = 0,
        serialNum: UInt32 = 0
    var sizeInMillimeters = CGSize.zero
}
class FakeVirtualDisplaySettings {
    var hiDPI = true
    var modes = [FakeVirtualDisplayMode]()
}
class FakeVirtualDisplayMode {
    let width: UInt, height: UInt
    init?(width: UInt, height: UInt, refreshRate: Double) {
        self.width = width
        self.height = height
    }
}
final class FakeVirtualDisplay {
    let displayID: UInt32
    let born = Date()
    init?(descriptor: FakeVirtualDisplayDescriptor) {
        Fake.lastID += 1
        displayID = Fake.lastID
        Fake.layout[displayID] = CGPoint(x: Int(displayID) * 1000, y: 0)
        Fake.sizes[displayID] = CGSize(width: Int(descriptor.maxPixelsWide), height: Int(descriptor.maxPixelsHigh))
    }
    func apply(_ config: FakeVirtualDisplaySettings) -> Bool { !Fake.failApply }
    deinit {
        Fake.verify(Date().timeIntervalSince(born) > 2.44, "过早释放临时屏")
        Fake.layout[displayID] = nil
        Fake.sizes[displayID] = nil
        Fake.verify(!Fake.layout.isEmpty, "释放后没有任何屏幕")
        if !Fake.layout.values.contains(.zero), let d = Fake.layout.keys.first { Fake.layout[d] = .zero }
        if Fake.video == displayID { Fake.video = mockMainID() }
        Fake.released += 1
    }
}
func mockMainID() -> UInt32 { Fake.layout.first(where: { $0.value == .zero })?.key ?? 0 }
func mockMode(_ id: UInt32) -> CGSize? { Fake.sizes[id] }
extension DeviceConfig {
    func isExactMode(_ size: CGSize) -> Bool { size == CGSize(width: width, height: height) }
}
@main struct DesktopTests {
    static func spin(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    static func wait(_ limit: Double, _ reason: String, _ good: () -> Bool) {
        let stop = Date().addingTimeInterval(limit)
        while !good() && Date() < stop { spin(0.05) }
        Fake.verify(good(), reason)
    }
    static func main() throws {
        if CommandLine.arguments.contains("--topology") {
            try TopologyTests.run()
            return
        }
        if CommandLine.arguments.contains("--trial") {
            checkTrial()
            return
        }
        let c = Coordinator()
        c.registerHotkey = { true }
        c.start()
        spin(1.2)
        Fake.verify(c.display.idle && Fake.offEvents == 0, "未经授权不能建屏")
        Fake.trusted = true
        spin(1.3)
        Fake.verify(c.display.idle && c.original, "原版仍在运行")
        Fake.previousRunning = false
        Fake.ready = false
        wait(8, "启动等待期结束") { c.display.screenID != nil }
        spin(3.3)
        Fake.verify(Fake.offEvents == 0, "缺少恢复保护")
        Fake.ready = true
        wait(4, "保护就绪接管") { c.matched && Fake.offEvents == 1 }
        print("通过：权限、原版互斥、等待恢复保护、接管")
        let first = c.display.screenID
        Fake.label = .collapsed
        spin(2)
        Fake.verify(c.display.screenID == first && Fake.restored == 0, "详情收起保留屏幕")
        Fake.label = .identified("Pad B")
        wait(7, "设备 A 到 B 交接") { c.display.current?.name == "Pad B" && c.matched && Fake.released == 1 }
        Fake.label = .identified("Pad C")
        wait(8, "同尺寸不同名交接") { c.display.current?.name == "Pad C" && c.matched && Fake.released == 2 }
        Fake.verify(Fake.offEvents == 1 && Fake.restored == 0, "切换期间不应闪回原屏")
        print("通过：收起详情、不同尺寸换机、同尺寸换机")
        Fake.label = .idle
        Fake.video = nil
        wait(15, "断连后恢复") { c.display.idle && Fake.layout == [1: .zero] && Fake.restored == 1 }
        print("通过：断连先恢复原屏再释放虚拟屏")
        Fake.label = .identified("Pad A")
        Fake.video = 1
        Fake.switchVideo = false
        wait(24, "切换失败时恢复") { c.needsRetry && c.display.idle && Fake.restored == 2 }
        let issued = Fake.offEvents
        spin(2)
        Fake.verify(Fake.offEvents == issued, "失败不能连续重试")
        print("通过：未确认新视频屏时自动回退且不反复关屏")
        Fake.switchVideo = true
        Fake.video = 1
        c.retry()
        wait(7, "恢复后重试") { c.matched && Fake.offEvents == issued + 1 }
        c.restorePhysical()
        wait(10, "手动恢复") { c.needsRetry && c.display.idle && Fake.layout == [1: .zero] }
        print("通过：手动恢复与重试")
        Fake.panels[2] = makePanel(2)
        Fake.layout[2] = CGPoint(x: -1920, y: 200)
        let original = Fake.layout
        Fake.video = 2
        c.retry()
        wait(6, "多屏手选应建屏") { c.display.current != nil && !c.display.preparing }
        spin(2.0)
        Fake.verify(
            !c.display.physicalOff && mockMainID() == 1 && Fake.layout[2] == original[2],
            "未同意多屏切离时不应关屏或移动主屏")
        Fake.overlapping = true
        c.change { $0.autoSelectMultiple = true }
        spin(1.8)
        Fake.verify(!c.display.physicalOff && mockMainID() == 1, "同时采集两块屏幕不得关屏")
        Fake.overlapping = false
        wait(8, "多屏确认后从外接副屏切到临时屏") { c.matched && c.display.physicalOff }
        Fake.verify(Fake.suspended == [1, 2], "多屏凭据不完整")
        c.restorePhysical()
        wait(10, "同时恢复主屏和负坐标排列") { c.display.idle && Fake.layout == original }
        print("通过：内建屏、外接副屏、多屏独立确认、多路视频保护、负坐标及原主屏恢复")
        Fake.mirrored = [1, 2]
        c.retry()
        wait(5, "镜像布局不能接管") { c.needsRetry && c.display.idle }
        Fake.mirrored = []
        Fake.panels[2] = makePanel(2, .other, "第三方虚拟屏")
        c.retry()
        wait(5, "第三方虚拟屏不能接管") { c.needsRetry && c.display.idle }
        Fake.layout[2] = nil
        Fake.panels[2] = nil
        Fake.panels[1] = makePanel(1, .external, "外接 4K")
        Fake.video = 1
        c.change { $0.autoSelectMultiple = false }
        c.retry()
        wait(8, "换成普通外接屏后无需型号白名单") { c.matched && c.display.physicalOff }
        Fake.ready = false
        wait(10, "主程序失去恢复进程时回退") { c.needsRetry && c.display.idle && Fake.layout == [1: .zero] }
        let before = Fake.offEvents
        Fake.ready = true
        c.change { $0.autoSelect = false }
        c.retry()
        wait(7, "手动模式准备虚拟屏") { c.display.current != nil && !c.display.preparing }
        spin(2.0)
        Fake.verify(Fake.offEvents == before && Fake.layout.count == 2 && !c.display.physicalOff, "手动模式不能关屏")
        Fake.video = c.display.screenID
        wait(2, "手选屏幕后确认视频") { c.matched }
        Fake.trusted = false
        wait(10, "撤销权限时恢复") { c.display.idle && Fake.layout == [1: .zero] }
        print("通过：多显示器、失去恢复进程、手动选屏、权限撤销")
        Fake.failApply = true
        Fake.trusted = true
        Fake.video = 1
        c.change { $0.autoSelect = true }
        wait(11, "创建配置失败应安全释放") { c.needsRetry && c.display.idle && Fake.layout == [1: .zero] }
        Fake.verify(Fake.offEvents == before, "虚拟屏配置失败不应临时关屏")
        print("通过：虚拟屏配置失败时保留原屏")
        Fake.failApply = false
        Fake.rejectMain = true
        c.retry()
        wait(10, "系统拒绝更换主屏后应保留原屏") { c.needsRetry && c.display.idle }
        Fake.verify(Fake.offEvents == before && Fake.layout == [1: .zero], "主屏切换失败不应关屏")
        Fake.rejectMain = false
        c.change { $0.autoSelect = false }
        c.retry()
        wait(7, "手动选屏准备") { c.display.current != nil && !c.display.preparing }
        let remaining = c.display.screenID!
        Fake.layout[1] = nil
        Fake.layout[remaining] = .zero
        Fake.video = remaining
        wait(5, "原屏拔除应保留临时屏") { c.needsRetry && c.display.waitingForDesktop }
        spin(3.0)
        Fake.verify(c.display.screenID == remaining && Fake.layout == [remaining: .zero], "提前释放最后一块屏幕")
        Fake.layout[1] = CGPoint(x: 1500, y: 0)
        wait(10, "原屏接回后清理最后一块临时屏") { c.display.idle && Fake.layout == [1: .zero] }
        print("通过：系统拒绝更换主屏、拔屏保留最后画面、原屏接回后恢复")
        Fake.video = 1
        c.change { $0.autoSelect = true }
        c.retry()
        wait(8, "退出测试准备") { c.matched && c.display.physicalOff }
        var finished = false
        c.shutdown { finished = true }
        wait(10, "正常退出") { finished && Fake.layout == [1: .zero] }
        print("通过：应用退出时恢复原屏")
        Fake.verify(Fake.offEvents == Fake.restored, "恢复次数不一致")
        Fake.verify(!PhysicalDisplays.hasPending && !PhysicalDisplays.hasSession, "退出时有残留恢复记录")
        print("模拟完成，所有原屏切离操作均已配对恢复")
    }
}
