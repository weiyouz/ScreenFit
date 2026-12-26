import CoreGraphics
import Foundation

enum DisplayHardware {
    static var available: Bool { true }
    static var main: UInt32 { mockMainID() }

    static func online() -> [UInt32] { Array(Fake.layout.keys) }
    static func active(_ id: UInt32) -> Bool { Fake.layout[id] != nil && !Fake.mirrored.contains(id) }
    static func canEnable(_ id: UInt32) -> Bool {
        Fake.layout[id] == nil && !Fake.mirrored.contains(id) && Fake.panels[id] != nil
    }
    static func companion(_ id: UInt32) -> Bool { Fake.sizes[id] != nil }

    static func identity(_ id: UInt32) -> ScreenIdentity {
        if let key = Fake.panels[id]?.key { return key }
        return ScreenIdentity(id: id, uuid: nil, vendor: companion(id) ? 0x5555 : 0, model: 0, serial: 0)
    }
    static func resolve(_ saved: ScreenIdentity) -> UInt32? {
        Fake.panels.keys.first { saved.matches(identity($0)) }
    }
    static func snapshot(_ id: UInt32) -> NativeScreen? {
        guard let p = Fake.panels[id], let o = Fake.layout[id] else { return nil }
        return NativeScreen(key: p.key, label: p.label, kind: p.kind, mode: p.mode, x: Int32(o.x), y: Int32(o.y))
    }
    static func isTarget(_ id: UInt32, config: DeviceConfig) -> Bool {
        main == id && active(id) && companion(id) && mockMode(id).map(config.isExactMode) == true
    }
    static func change(_ items: [NativeScreen], on: Bool, desktop: Bool = false) -> CGError {
        if !on {
            let ids = Set(items.map(\.id))
            Fake.verify(PhysicalDisplays.pending?.ids == ids, "关屏前未保存全部恢复凭据")
            Fake.verify(
                Fake.ready && Fake.video.map(ids.contains) == true && Set(online()) == ids.union([main]),
                "切离前视频屏或显示器集合错误")
            Fake.verify(companion(main) && ids.allSatisfy(active), "切离前目标未就绪")
            if Fake.rejectOff { return .failure }
            for id in ids { Fake.layout[id] = nil }
            Fake.offEvents += 1
            Fake.suspended = ids
            if Fake.switchVideo { Fake.video = main } else { Fake.video = nil }
        } else {
            for item in items {
                guard let id = resolve(item.key) else { return .failure }
                Fake.verify(canEnable(id), "错误启用未知或已经在线的原屏")
                Fake.enabledIDs.append(id)
                if Fake.independent.contains(id) && !desktop { continue }
                let point = Fake.layout.isEmpty ? CGPoint.zero : CGPoint(x: 2600 + Int(id) * 500, y: 0)
                Fake.layout[id] = point
            }
            if !Fake.suspended.isEmpty && Fake.suspended.allSatisfy(active) {
                Fake.restored += 1
                Fake.suspended = []
            }
        }
        return .success
    }
    static func promote(_ id: UInt32, among ids: [UInt32]) -> CGError {
        guard !Fake.rejectMain, let point = Fake.layout[id] else { return .failure }
        for d in ids {
            let old = Fake.layout[d]!
            Fake.layout[d] = CGPoint(x: old.x - point.x, y: old.y - point.y)
        }
        return .success
    }
    static func restoreMode(_ original: NativeScreen, id: UInt32) -> Bool {
        guard let p = snapshot(id), original.key.matches(p.key) else { return false }
        Fake.panels[id] = NativeScreen(
            key: p.key, label: p.label, kind: p.kind, mode: original.mode, x: p.x, y: p.y)
        return true
    }
    static func position(_ screens: [UInt32: NativeScreen]) -> CGError {
        Fake.verify(Set(online()) == Set(screens.keys), "不应改动新插入的显示器")
        for (id, screen) in screens {
            Fake.verify(screen.key.matches(identity(id)), "不能根据旧编号改动另一台同型号显示器")
            Fake.layout[id] = CGPoint(x: Int(screen.x), y: Int(screen.y))
        }
        return .success
    }
}

func makePanel(
    _ id: UInt32, _ kind: PanelKind = .external, _ name: String = "Studio Screen",
    uuid: UUID? = UUID(), vendor: UInt32 = 0xAAAA, model: UInt32 = 0x7001, serial: UInt32 = 0
) -> NativeScreen {
    let key = ScreenIdentity(id: id, uuid: uuid, vendor: vendor, model: model, serial: serial)
    let mode = ScreenMode(width: 1920, height: 1080, pixelsX: 3840, pixelsY: 2160, hz: 59.94, modeID: 47)
    return NativeScreen(key: key, label: name, kind: kind, mode: mode, x: 0, y: 0)
}
