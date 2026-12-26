// 设备类型与配置持久化
import Foundation

enum DeviceKind: String, Codable, CaseIterable, Identifiable {
    case computer, tablet, phone
    var id: String { rawValue }
    var label: String {
        switch self {
        case .computer: return "电脑"
        case .tablet: return "平板"
        case .phone: return "手机"
        }
    }
}

enum Presets {
    /// 首次配置时的类型预填：UU「电脑」组 → 电脑；名称含 iPad/Pad → 平板；其余 → 手机
    static func guessKind(name: String, isComputerGroup: Bool) -> DeviceKind {
        if isComputerGroup { return .computer }
        return name.lowercased().contains("pad") ? .tablet : .phone
    }
}

/// A reference panel is distinct from the streamed size. Older profiles have no reference.
struct FitReference: Codable, Hashable {
    var panel: String?
    var w: Int
    var h: Int
    var margin: Int?

    static let margins = [0, 3, 6, 8]
    var valid: Bool {
        DeviceConfig.validSize.contains(w) && DeviceConfig.validSize.contains(h)
            && (margin.map(Self.margins.contains) ?? true)
            && (panel.map { $0.range(of: #"^[a-z0-9-]{1,72}$"#, options: .regularExpression) != nil } ?? true)
    }

    func suits(width: Int, height: Int) -> Bool {
        guard valid, DeviceConfig.validSize.contains(width), DeviceConfig.validSize.contains(height) else { return false }
        guard let margin else { return true }
        let idealHeight = Double(width * h) / Double(w) * (1 - Double(margin) / 50)
        // On portrait displays, rounding the short axis by one pixel can shift the long axis.
        return abs(idealHeight - Double(height)) <= 1.01 + Double(h) / Double(w)
    }
}

struct SavedDisplay: Codable, Hashable {
    var w: Int
    var h: Int
    var hd: Bool
    var reference: FitReference

    var valid: Bool {
        reference.suits(width: w, height: h) && (!hd || w.isMultiple(of: 2) && h.isMultiple(of: 2))
    }
}


struct DeviceConfig: Codable, Identifiable, Hashable {
    var name: String
    var kind: DeviceKind
    /// Stream dimensions may differ from the panel’s native size. Zero means not configured.
    var width: Int
    var height: Int
    var hiDPI: Bool = true
    /// 从 UU「全部设备」导入时记下的分组与系统类型（用于按 UU 的样子分组、显示图标）
    var uuComputer: Bool?
    var platform: String?
    // 暂停单台设备时仍保留它的类型，重新开启无需猜测。
    var inactiveKind: DeviceKind?
    var alias: String?
    var reference: FitReference?
    var favorites: [SavedDisplay]?

    static func validName(_ value: String, limit: Int = 255) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= limit * 4
            && value.count <= limit && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    var validOptions: Bool {
        (alias.map { Self.validName($0, limit: 64) } ?? true)
            && (platform.map { $0.isEmpty || Self.validName($0, limit: 48) } ?? true)
            && (reference?.suits(width: width, height: height) ?? true)
            && (favorites.map { $0.count <= 8 && $0.allSatisfy { $0.valid } && Set($0).count == $0.count } ?? true)
    }
    func sameScreen(as device: DeviceConfig?) -> Bool {
        guard let device else { return false }
        return name == device.name && width == device.width && height == device.height && hiDPI == device.hiDPI
    }
    var id: String { name }
    var inComputerGroup: Bool { uuComputer ?? (kind == .computer) }

    /// 填了合理的分辨率才建虚拟屏
    var hasSize: Bool {
        DeviceConfig.validSize.contains(width) && DeviceConfig.validSize.contains(height)
            && (!hiDPI || width.isMultiple(of: 2) && height.isMultiple(of: 2))
    }
    static let validSize = 320...8192

    var sizeLabel: String { "\(width)×\(height)\(hiDPI ? " 高清" : "")" }

    static func make(name: String, kind: DeviceKind) -> DeviceConfig {
        DeviceConfig(name: name, kind: kind, width: 0, height: 0)
    }
}

struct TrialState: Encodable {
    let id: String
    let remaining: Int
    let ready: Bool
}

struct AppConfig: Codable {
    var devices: [DeviceConfig] = []
    var paused = false
    var autoSelect = false
    var autoExpand = true
    // 旧配置缺少此键。多屏同时切离比单屏影响更大，须在本机单独开启。
    var autoSelectMultiple: Bool?
    var allowsMultiple: Bool { autoSelectMultiple == true }
}

struct ProfileFile: Codable {
    var format: Int?
    var devices: [DeviceConfig]
    private static func canImport(_ device: DeviceConfig) -> Bool {
        DeviceConfig.validName(device.name) && device.validOptions
            && (device.kind == .computer || device.inactiveKind == nil)
    }
    var mobile: [DeviceConfig] {
        var seen = Set<String>()
        return devices.filter {
            !$0.inComputerGroup && ($0.kind != .computer || (format == 2 && ($0.inactiveKind == .phone || $0.inactiveKind == .tablet)))
                && $0.hasSize && Self.canImport($0)
                && seen.insert($0.name).inserted
        }
    }
}

final class ConfigStore {
    static let shared = ConfigStore()
    // 兼容 1.2.0 的配置、互斥锁与原屏恢复记录，改名后继续使用同一数据目录。
    static let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("UUAdaptive", isDirectory: true)
    static let original = dir.deletingLastPathComponent().appendingPathComponent("UUDisplay/config.json")
    // 通用版不包含个人目录，使用原生文件选择器。
    static let sharedFile: URL? = {
        guard let path = Bundle.main.object(forInfoDictionaryKey: "UUProfileFolder") as? String,
            !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { return nil }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path, isDirectory: true)
            .appendingPathComponent("设备分辨率.json")
    }()
    static let local = dir.appendingPathComponent("config.json")
    private(set) var config: AppConfig
    private(set) var loadFailure = false

    static func mobile(at path: URL) -> [DeviceConfig] {
        guard let data = try? Data(contentsOf: path),
            let file = try? JSONDecoder().decode(ProfileFile.self, from: data),
            file.format == nil || file.format == 1 || file.format == 2
        else { return [] }
        return file.mobile
    }

    private init() {
        try? FileManager.default.createDirectory(
            at: Self.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if FileManager.default.fileExists(atPath: Self.local.path) {
            do {
                config = try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: Self.local))
            } catch {
                loadFailure = true
                config = AppConfig(paused: true)
                Log.info("本地配置无法读取，暂停操作，原文件未变")
            }
        } else {
            var profiles = Self.mobile(at: Self.original)
            if profiles.isEmpty, let file = Self.sharedFile { profiles = Self.mobile(at: file) }
            config = AppConfig(devices: profiles)
            do { try save(config) } catch {
                loadFailure = true
                config.paused = true
            }
        }
    }

    func save(_ next: AppConfig) throws {
        guard !loadFailure else { throw CocoaError(.fileReadCorruptFile) }
        try Self.write(next, to: Self.local)
        config = next
    }
    static func write<T: Encodable>(_ object: T, to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(object).write(to: url, options: .atomic)
    }
}
