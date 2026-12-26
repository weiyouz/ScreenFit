import CoreGraphics
import Foundation

// CGDirectDisplayID 只在当前枚举中有效。同一接口换了显示器，不能凭编号操作它。
struct ScreenIdentity: Codable, Equatable {
    let id: CGDirectDisplayID
    let uuid: UUID?
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32

    func matches(_ candidate: ScreenIdentity) -> Bool {
        guard vendor == candidate.vendor, model == candidate.model, serial == candidate.serial else { return false }
        if let uuid { return candidate.uuid == uuid }
        return candidate.id == id
    }
}

enum PanelKind: String, Codable {
    case builtIn, external, other

    static func classify(builtIn: Bool, companion: Bool, info: [String: Any]) -> PanelKind {
        func flag(_ key: String) -> Bool? { (info[key] as? NSNumber)?.boolValue }
        // 外接显示器须有系统的硬件判定。不能把「不是本应用的虚拟屏」等同于物理屏。
        guard !companion, flag("kCGDisplayIsVirtualDevice") != true, flag("kCGDisplayIsAirPlay") != true,
            flag("kCGDisplayIsDFR") != true, flag("kCGDisplayIsSidecar") != true,
            flag("kCGDisplayIsHydraDestinationDisplay") != true
        else { return .other }
        if builtIn { return .builtIn }
        guard flag("kCGDisplayIsVirtualDevice") == false else { return .other }
        return .external
    }
}

struct ScreenMode: Codable, Equatable {
    let width: Int, height: Int, pixelsX: Int, pixelsY: Int
    let hz: Double
    let modeID: Int32?
    var valid: Bool {
        width > 0 && height > 0 && pixelsX > 0 && pixelsY > 0 && hz.isFinite && hz >= 0
    }
    func matches(_ other: ScreenMode) -> Bool {
        width == other.width && height == other.height && pixelsX == other.pixelsX && pixelsY == other.pixelsY
            && abs(other.hz - hz) < 0.12
    }
}

struct NativeScreen: Codable, Equatable {
    let key: ScreenIdentity
    let label: String
    let kind: PanelKind
    let mode: ScreenMode
    let x: Int32, y: Int32
    var id: CGDirectDisplayID { key.id }
    var isPrimary: Bool { x == 0 && y == 0 }
}

struct NativeLayout: Codable, Equatable {
    let nonce: String
    let screens: [NativeScreen]
    var ids: Set<CGDirectDisplayID> { Set(screens.map(\.id)) }
    var valid: Bool {
        !nonce.isEmpty && !screens.isEmpty && screens.count == ids.count && !ids.contains(0)
            && screens.allSatisfy { $0.kind != .other && $0.mode.valid }
            && screens.filter(\.isPrimary).count == 1
    }
    // 遇到无法区分的同型号显示器，仍可让用户手动选屏。
    var canSuspend: Bool {
        valid && Set(screens.compactMap(\.key.uuid)).count == screens.count
    }
    var title: String {
        screens.count == 1 ? screens[0].label : "\(screens.count) 块原屏"
    }
}

extension DeviceConfig {
    func isExactMode(_ mode: CGDisplayMode) -> Bool {
        let scale = hiDPI ? 2 : 1
        return mode.pixelWidth == width && mode.pixelHeight == height && mode.width * scale == width
            && mode.height * scale == height
    }
}
