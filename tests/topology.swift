import CoreGraphics
import Foundation

// 只调用内存硬件层，读写真实格式的恢复凭据。所有文件都在临时目录中。
enum TopologyTests {
    static let profile = DeviceConfig(name: "Pad", kind: .tablet, width: 2880, height: 1800)
    static let target: UInt32 = 27

    static func run() throws {
        let root = ConfigStore.dir
        let record = root.appendingPathComponent("display-recovery.json")
        let session = root.appendingPathComponent("session.json")
        func reset(_ panel: NativeScreen) {
            precondition(!PhysicalDisplays.hasSession && !PhysicalDisplays.hasPending)
            Fake.panels = [1: panel]
            Fake.layout = [1: .zero]
            Fake.sizes = [:]
            Fake.suspended = []
            Fake.enabledIDs = []
            Fake.independent = []
            Fake.video = 1
            Fake.ready = true
            Fake.rejectOff = false
        }
        func promote() {
            Fake.layout[target] = CGPoint(x: 3600, y: 0)
            Fake.sizes[target] = CGSize(width: profile.width, height: profile.height)
            precondition(DisplayHardware.promote(target, among: DisplayHardware.online()) == .success)
        }
        func finish() {
            Fake.layout[target] = nil
            Fake.sizes[target] = nil
            precondition(PhysicalDisplays.restoreLayout() == .success)
            precondition(!PhysicalDisplays.hasPending && !PhysicalDisplays.hasSession)
        }
        func disable(_ group: NativeLayout, from id: UInt32 = 1) -> CGError {
            PhysicalDisplays.disable(group, whileUsing: target, config: profile, source: id)
        }
        let real = ["kCGDisplayIsVirtualDevice": false]
        precondition(PanelKind.classify(builtIn: true, companion: false, info: [:]) == .builtIn)
        precondition(PanelKind.classify(builtIn: false, companion: false, info: real) == .external)
        precondition(PanelKind.classify(builtIn: false, companion: false, info: [:]) == .other)
        precondition(PanelKind.classify(builtIn: false, companion: true, info: real) == .other)
        for key in [
            "kCGDisplayIsVirtualDevice", "kCGDisplayIsAirPlay", "kCGDisplayIsSidecar", "kCGDisplayIsDFR",
            "kCGDisplayIsHydraDestinationDisplay",
        ] {
            var screen = real
            screen[key] = true
            precondition(PanelKind.classify(builtIn: false, companion: false, info: screen) == .other)
        }
        let a = makePanel(1)
        let b = makePanel(2, .builtIn, "Laptop")
        let c = makePanel(3)
        reset(a)
        Fake.panels[2] = b
        Fake.panels[3] = c
        Fake.layout[2] = CGPoint(x: 1920, y: 30)
        Fake.layout[3] = CGPoint(x: -1920, y: -460)
        let initial = Fake.layout
        let group = PhysicalDisplays.begin()!
        precondition(group.canSuspend && group.screens.count == 3)
        promote()
        precondition(disable(group, from: 8) == .invalidOperation && !PhysicalDisplays.hasPending)
        Fake.video = 3
        precondition(disable(group, from: 3) == .success && PhysicalDisplays.pending == group)
        precondition(Fake.layout.keys.sorted() == [target])
        Fake.independent = [2]
        precondition(PhysicalDisplays.restore(reason: "主进程超时"))
        precondition(Fake.enabledIDs.filter { $0 == 2 }.count == 2)
        finish()
        precondition(Fake.layout == initial)
        print("通过：三屏一并切离、独立输出恢复、双同型号无序列号屏幕、原主屏与排列")

        reset(a)
        let tag = PhysicalDisplays.begin()!
        promote()
        Fake.panels[1] = makePanel(1)
        precondition(disable(tag) == .invalidOperation && !PhysicalDisplays.hasPending)
        Fake.panels[1] = a
        Fake.panels[2] = b
        Fake.layout[2] = CGPoint(x: -2000, y: 0)
        precondition(disable(tag) == .invalidOperation && !PhysicalDisplays.hasPending)
        Fake.layout[2] = nil
        Fake.panels[2] = nil
        precondition(disable(tag) == .success)
        Fake.panels[1] = makePanel(1)
        precondition(!PhysicalDisplays.restore(reason: "换了另一块屏"))
        precondition(Fake.enabledIDs.isEmpty && PhysicalDisplays.pending == tag)
        Fake.panels[7] = makePanel(7, uuid: a.key.uuid)
        precondition(PhysicalDisplays.restore(reason: "原屏改用新编号"))
        precondition(Fake.enabledIDs == [7])
        finish()
        precondition(Fake.layout == [7: .zero])
        print("通过：切离前热插拔拦截、同编号换屏不写入、原屏换编号可恢复")

        reset(a)
        let denied = PhysicalDisplays.begin()!
        promote()
        Fake.rejectOff = true
        precondition(disable(denied) == .failure && !PhysicalDisplays.hasPending)
        precondition(Fake.enabledIDs.isEmpty && Fake.layout[1] != nil)
        finish()
        reset(a)
        Fake.panels[2] = makePanel(2, uuid: a.key.uuid)
        Fake.layout[2] = CGPoint(x: 1920, y: 0)
        let ambiguous = PhysicalDisplays.begin()!
        promote()
        precondition(
            !ambiguous.canSuspend && disable(ambiguous) == .invalidOperation && !PhysicalDisplays.hasPending)
        finish()
        reset(makePanel(1, uuid: nil))
        let uncertain = PhysicalDisplays.begin()!
        precondition(!uncertain.canSuspend && disable(uncertain) == .invalidOperation)
        finish()
        let badData = Data("corrupted".utf8)
        try badData.write(to: record)
        precondition(PhysicalDisplays.hasPending && PhysicalDisplays.pending == nil)
        precondition(PhysicalDisplays.begin() == nil && !PhysicalDisplays.restore(reason: "记录损坏"))
        let preserved = try Data(contentsOf: record)
        precondition(preserved == badData && Fake.enabledIDs.isEmpty)
        try FileManager.default.removeItem(at: record)
        print("通过：系统拒绝切离、重复或缺失 UUID、恢复记录损坏时保留原屏")

        reset(makePanel(1, .external, "HDP-V104", vendor: 0x843, model: 0x104, serial: 900))
        let legacy = Data(
            #"{"id":1,"serial":900,"width":1920,"height":1080,"pixelsX":3840,"pixelsY":2160,"hz":24.0,"nonce":"before"}"#
                .utf8)
        try legacy.write(to: LegacyDisplay.marker)
        try Data(#"{"1":[0.0,0.0]}"#.utf8).write(to: session)
        Fake.layout = [:]
        precondition(PhysicalDisplays.restore(reason: "旧版升级") && Fake.enabledIDs == [1])
        finish()
        precondition(DisplayHardware.snapshot(1)?.mode.hz == 24.0)
        print("通过：旧版 V104 凭据、刷新率和单屏布局恢复")
    }
}
