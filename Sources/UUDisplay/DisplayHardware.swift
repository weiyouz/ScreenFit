import CoreGraphics
import Darwin
import Foundation

extension ScreenMode {
    init(_ current: CGDisplayMode) {
        self.init(
            width: current.width, height: current.height, pixelsX: current.pixelWidth, pixelsY: current.pixelHeight,
            hz: current.refreshRate, modeID: current.ioDisplayModeID)
    }
}

// 所有会改变真实桌面的操作集中在这里。测试改用内存后端。
enum DisplayHardware {
    private typealias Enable = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
    private typealias CopyInfo = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private typealias CopyUUID = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFUUID>?
    private typealias FindID = @convention(c) (CFUUID) -> CGDirectDisplayID
    private static func symbol<T>(_ name: String) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) }
    }
    private static let enable: Enable? = symbol("CGSConfigureDisplayEnabled")
    private static let independent: Enable? = symbol("SLSConfigureDisplayIndependentOutput")
    private static let infoFor: CopyInfo? = symbol("CoreDisplay_DisplayCreateInfoDictionary")
    private static let uuidFor: CopyUUID? = symbol("CGDisplayCreateUUIDFromDisplayID")
    private static let displayFor: FindID? = symbol("CGDisplayGetDisplayIDFromUUID")

    static var available: Bool { enable != nil && independent != nil && uuidFor != nil && displayFor != nil }
    static var main: CGDirectDisplayID { CGMainDisplayID() }
    static func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success, count == ids.count else { return [] }
        return ids
    }
    static func active(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsOnline(id) != 0 && CGDisplayIsActive(id) != 0 && CGDisplayIsInMirrorSet(id) == 0
    }
    static func canEnable(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsInMirrorSet(id) == 0 && CGDisplayIsOnline(id) == 0
    }
    static func companion(_ id: CGDirectDisplayID) -> Bool { CGDisplayVendorNumber(id) == DisplayManager.vendorID }

    static func identity(_ id: CGDirectDisplayID) -> ScreenIdentity {
        let uuid = uuidFor?(id)?.takeRetainedValue().flatMapUUID
        return ScreenIdentity(
            id: id, uuid: uuid, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
            serial: CGDisplaySerialNumber(id))
    }

    static func resolve(_ key: ScreenIdentity) -> CGDirectDisplayID? {
        // 优先使用 UUID，原编号仅在硬件身份仍匹配时才可用。
        if let uuid = key.uuid, let ref = CFUUIDCreateFromString(nil, uuid.uuidString as CFString),
            let id = displayFor?(ref), id != 0
        {
            let current = identity(id)
            if key.matches(current) { return id }
            // 已停用的端口可能只能从 UUID 反查。只在系统指向原端口、硬件信息相符时用于重新启用。
            if id == key.id, current.uuid == nil, canEnable(id),
                current.vendor == key.vendor, current.model == key.model, current.serial == key.serial
            {
                return id
            }
        }
        if key.matches(identity(key.id)) { return key.id }
        // 热插拔期间 ID 映射可能滞后，重新枚举，不能按型号猜。
        let matches = online().filter { key.matches(identity($0)) }
        return matches.count == 1 ? matches.first : nil
    }

    static func snapshot(_ id: CGDirectDisplayID) -> NativeScreen? {
        guard !companion(id), let current = CGDisplayCopyDisplayMode(id) else { return nil }
        let data = (infoFor?(id)?.takeRetainedValue() as? [String: Any]) ?? [:]
        let kind = PanelKind.classify(builtIn: CGDisplayIsBuiltin(id) != 0, companion: false, info: data)
        let names = data["DisplayProductName"] as? [String: String] ?? [:]
        let preferred = Bundle.preferredLocalizations(from: Array(names.keys), forPreferences: [L10n.code, "en"])
        let rawName = preferred.compactMap { names[$0] }.first ?? names.values.sorted().first ?? ""
        let label = rawName.components(separatedBy: .controlCharacters).joined().trimmingCharacters(
            in: .whitespaces)
        let fallback = kind == .builtIn ? tr("local.builtin") : tr("history.screen", String(id))
        let o = CGDisplayBounds(id).origin
        guard let x = Int32(exactly: o.x), let y = Int32(exactly: o.y) else { return nil }
        return NativeScreen(
            key: identity(id), label: label.isEmpty ? fallback : String(label.prefix(80)),
            kind: kind, mode: ScreenMode(current), x: x, y: y)
    }

    static func isTarget(_ id: CGDirectDisplayID, config: DeviceConfig) -> Bool {
        active(id) && main == id && companion(id) && CGDisplayModelNumber(id) == DisplayManager.productID
            && CGDisplayCopyDisplayMode(id).map(config.isExactMode) == true
    }

    private static func transaction(_ work: (CGDisplayConfigRef) -> CGError) -> CGError {
        var tmp: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&tmp) == .success, let cfg = tmp else { return .failure }
        let result = work(cfg)
        if result != .success {
            CGCancelDisplayConfiguration(cfg)
            return result
        }
        return CGCompleteDisplayConfiguration(cfg, .forSession)
    }

    static func change(_ entries: [NativeScreen], on: Bool, desktop: Bool = false) -> CGError {
        guard !entries.isEmpty, let operation = desktop ? independent : enable else { return .failure }
        return transaction { cfg in
            for item in entries {
                guard let id = resolve(item.key), on ? canEnable(id) : id == item.id && active(id),
                    !companion(id)
                else { return .invalidOperation }
                let result = operation(cfg, id, desktop ? false : on)
                guard result == .success else { return result }
            }
            return .success
        }
    }

    static func promote(_ id: CGDirectDisplayID, among ids: [CGDirectDisplayID]) -> CGError {
        guard ids.contains(id), companion(id), Set(ids) == Set(online()), ids.allSatisfy(active) else {
            return .invalidOperation
        }
        return transaction { cfg in
            let target = CGDisplayBounds(id).origin
            for d in ids {
                let o = CGDisplayBounds(d).origin
                guard let x = Int32(exactly: o.x - target.x), let y = Int32(exactly: o.y - target.y) else {
                    return .invalidOperation
                }
                let result = CGConfigureDisplayOrigin(cfg, d, x, y)
                guard result == .success else { return result }
            }
            return .success
        }
    }

    static func restoreMode(_ original: NativeScreen, id: CGDirectDisplayID) -> Bool {
        guard active(id), original.key.matches(identity(id)), let current = CGDisplayCopyDisplayMode(id) else {
            return false
        }
        if original.mode.matches(ScreenMode(current)) { return true }
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? [])
            .filter { original.mode.matches(ScreenMode($0)) }
        guard let desired = modes.first(where: { $0.ioDisplayModeID == original.mode.modeID }) ?? modes.first,
            active(id), original.key.matches(identity(id))
        else { return false }
        return CGDisplaySetDisplayMode(id, desired, nil) == .success
            && CGDisplayCopyDisplayMode(id).map { original.mode.matches(ScreenMode($0)) } == true
    }

    static func position(_ positions: [CGDirectDisplayID: NativeScreen]) -> CGError {
        guard !positions.isEmpty, Set(positions.keys) == Set(online()) else { return .invalidOperation }
        if positions.allSatisfy({ id, panel in
            active(id) && panel.key.matches(identity(id))
                && CGDisplayBounds(id).origin == CGPoint(x: Int(panel.x), y: Int(panel.y))
        }) {
            return .success
        }
        return transaction { cfg in
            for (id, panel) in positions {
                guard active(id), panel.key.matches(identity(id)) else { return .invalidOperation }
                let result = CGConfigureDisplayOrigin(cfg, id, panel.x, panel.y)
                guard result == .success else { return result }
            }
            return .success
        }
    }
}

extension CFUUID {
    fileprivate var flatMapUUID: UUID? {
        guard let string = CFUUIDCreateString(nil, self) else { return nil }
        return UUID(uuidString: string as String)
    }
}
