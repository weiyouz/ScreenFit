import Foundation

struct DashboardError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Settings are sent as typed values. Names come from the native device list, never from script URLs.
struct DashboardRequest: Decodable {
    let op: String
    var key: String?
    var value: Bool?
    var name: String?
    var edit: DisplayEdit?
    var token: String?
    var manual: Bool?
    var selected: [String]?
    var share: CommunityProfile?
}

struct DisplayEdit: Codable, Equatable {
    var w: Int
    var h: Int
    var hd: Bool
    var on: Bool
    var kind: DeviceKind
    var alias: String?
    var reference: FitReference?
    var favorites: [SavedDisplay]?

    init(_ device: DeviceConfig) {
        w = device.width
        h = device.height
        hd = device.hiDPI
        on = device.kind != .computer
        alias = device.alias
        reference = device.reference
        favorites = device.favorites
        kind =
            on ? device.kind : device.inactiveKind ?? Presets.guessKind(name: device.name, isComputerGroup: false)
    }

    func applying(to source: DeviceConfig) throws -> DeviceConfig {
        guard kind == .tablet || kind == .phone, !source.inComputerGroup || source.kind == .computer,
            DeviceConfig.validName(source.name)
        else {
            throw DashboardError(tr("error.mobile"))
        }
        var d = source
        let label = alias?.trimmingCharacters(in: .whitespacesAndNewlines)
        d.alias = label?.isEmpty == true ? nil : label
        if !on {
            if source.kind != .computer { d.inactiveKind = source.kind }
            d.kind = .computer
            d.uuComputer = false
            guard d.validOptions else { throw DashboardError(tr("error.settings")) }
            return d
        }
        d.inactiveKind = nil
        d.kind = kind
        d.width = w
        d.height = h
        d.hiDPI = hd
        d.reference = reference
        d.favorites = favorites?.isEmpty == true ? nil : favorites
        guard d.validOptions else { throw DashboardError(tr("error.settings")) }
        d.uuComputer = false
        guard d.hasSize else { throw DashboardError(tr("error.size")) }
        return d
    }
}

/// Local presentation only. A label never replaces the identifier used by the connection engine.
/// Missing entries use the first saved dimensions as a stable reference for size presets.
struct DisplayStyle: Codable {
    var label: String?
    var rank: Int?
    var skin: String
    var sizes: [[Int]]
    var frame: [Int]
    var insets: Bool

    var valid: Bool {
        let validPair: ([Int]) -> Bool = { $0.count == 2 && $0.allSatisfy(DeviceConfig.validSize.contains) }
        return sizes.count == 3 && sizes.allSatisfy(validPair) && validPair(frame)
            && ["iris", "jade", "coral", "blue", "dusk"].contains(skin)
    }
    init(_ d: DeviceConfig) {
        let reference = d.reference.flatMap { $0.valid ? $0 : nil }
        let w = reference?.w ?? (d.hasSize ? d.width : 0)
        let h = reference?.h ?? (d.hasSize ? d.height : 0)
        label = d.alias
        skin = d.name.lowercased().contains("ipad") ? "blue" : d.kind == .phone ? "dusk" : "iris"
        insets = d.hasSize
        frame = [w, h]
        func pair(_ factor: Double) -> [Int] {
            let scale = min(8192 / Double(max(w, h)), max(320 / Double(min(w, h)), factor))
            return [w, h].map { Int((Double($0) * scale / 2).rounded()) * 2 }
        }
        sizes = d.hasSize ? [pair(0.9), [w, h], pair(1.1)] : []
    }
}

struct DeviceEntry: Encodable {
    let name: String
    let platform: String
    let style: DisplayStyle
    let display: DisplayEdit
    var suggestions: [String]?
    init(_ d: DeviceConfig, styles: [String: DisplayStyle]) {
        name = d.name
        platform = d.platform ?? ""
        display = DisplayEdit(d)
        let legacy = styles[name]
        var presentation = (d.reference == nil ? legacy : nil) ?? DisplayStyle(d)
        presentation.label = d.alias ?? (d.reference == nil ? legacy?.label : nil)
        presentation.rank = legacy?.rank
        if let legacy { presentation.skin = legacy.skin }
        presentation.insets = d.hasSize
        style = presentation
        if !d.hasSize {
            suggestions = DisplayLibrary.bundled.matches(name: name, platform: d.platform).map(\.id)
        }
    }
}

/// No account tokens, original logs or raw system events are sent to the settings window.
struct DashboardEvent: Encodable, Equatable {
    let time: String
    let day: String
    let type: String
    let who: String
    let title: String
    let detail: String
}

enum DashboardHistory {
    static func recent(from url: URL) -> [DashboardEvent] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        do {
            let length = try handle.seekToEnd()
            let limit: UInt64 = 160 * 1024
            try handle.seek(toOffset: length > limit ? length - limit : 0)
            let bytes = try handle.read(upToCount: Int(limit)) ?? Data()
            return parse(String(decoding: bytes, as: UTF8.self))
        } catch { return [] }
    }

    static func parse(_ text: String) -> [DashboardEvent] {
        let iso = ISO8601DateFormatter()
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "MM-dd HH:mm:ss"
        var events: [DashboardEvent] = []
        var names = [String: String]()
        var matched: String?
        let identified = "被控详情已匹配 "
        let created = "✅ 已创建虚拟屏 #"
        let confirmed = "已核实 UU 正在传输 #"
        for raw in text.split(separator: "\n") {
            guard raw.first == "[", let end = raw.firstIndex(of: "]"),
                let date = iso.date(from: String(raw[raw.index(after: raw.startIndex)..<end]))
            else { continue }
            let msg = String(raw[raw.index(after: end)...]).trimmingCharacters(in: .whitespaces)
            func add(_ type: String, _ who: String, _ title: String, _ detail: String) {
                let t = clock.string(from: date)
                events.append(
                    DashboardEvent(
                        time: String(t.suffix(8)), day: String(t.prefix(5)), type: type,
                        who: who, title: title, detail: detail))
            }
            if msg.hasPrefix(identified) {
                matched = String(msg.dropFirst(identified.count))
            } else if msg.hasPrefix(created) {
                let fields = msg.dropFirst(created.count).split(separator: " ", maxSplits: 1)
                if fields.count == 2 {
                    let parts = fields[1].split(separator: " ")
                    let suffix = parts.last == "高清" ? 2 : 1
                    if parts.count > suffix {
                        names[String(fields[0])] = parts.dropLast(suffix).joined(separator: " ")
                    }
                }
            } else if msg.hasPrefix(confirmed) {
                let fields = msg.dropFirst(confirmed.count).components(separatedBy: " · ")
                guard let number = fields.first, UInt32(number) != nil else { continue }
                let resolution = (fields.count > 1 ? fields[1] : "").replacingOccurrences(of: "×", with: " × ")
                    .replacingOccurrences(of: " 高清", with: " · HiDPI")
                add("match", names[number] ?? matched ?? tr("history.virtual"), tr("device.matched"),
                    resolution + " · " + tr("history.screen", number))
            } else if msg.hasPrefix("已恢复原屏（") || msg.hasPrefix("已恢复 V104（") {
                let parts = msg.components(separatedBy: "· ")
                let subject = parts.count > 1 ? parts.dropFirst().joined(separator: "· ") :
                    (msg.hasPrefix("已恢复 V104") ? "HDP-V104" : tr("history.original"))
                let who: String
                if subject.hasSuffix(" 块原屏"), let n = Int(subject.dropLast(" 块原屏".count)) {
                    who = tr("history.screens", String(n))
                } else { who = subject }
                let reason = parts[0].split(separator: "（").last?.split(separator: "）").first.map(String.init) ?? ""
                let detail = reason == "手动恢复" ? tr("history.manual") : L10n.event(reason)
                add("return", who, tr("local.online"), tr("history.restored", detail))
                matched = nil
            } else if msg.hasPrefix("已移除虚拟屏") && matched != nil {
                // Removing a retiring screen during a handover is not a completed restoration.
                continue
            } else if msg == "被控详情为未配置的设备" || msg == "多台设备正在控制"
                || msg.hasPrefix("未能确认 UU 接入") || msg.hasPrefix("仍未检测到 V104")
                || msg.hasPrefix("等待可用原屏") || msg.hasPrefix("显示器组合已变化") || msg.hasPrefix("原屏身份或布局无法确认")
                || msg.hasPrefix("仍未检测到全部原屏") || msg.hasPrefix("恢复记录无法校验")
                || msg.hasPrefix("未能还原显示器布局") || msg.hasPrefix("原屏模式不可用")
                || msg.hasPrefix("显示器配置未成功") || msg.hasPrefix("已请求恢复原屏")
                || msg.hasPrefix("虚拟屏创建失败") || msg.hasPrefix("当前显示器布局复杂")
                || msg.hasPrefix("恢复保护或视频检测失效") || msg.hasPrefix("新设备的显示模式未就绪")
                || msg.hasPrefix("UU 详情长时间无响应") || msg.hasPrefix("虚拟屏未按时上线")
            {
                let manual = msg.hasPrefix("已请求恢复原屏")
                if msg == "被控详情为未配置的设备" || msg == "多台设备正在控制" { matched = nil }
                add(manual ? "return" : "warn", matched ?? tr("history.mac"),
                    manual ? tr("history.manual") : tr("history.notice"), L10n.event(msg))
            } else if msg.hasPrefix("启动 ScreenFit") || msg.hasPrefix("启动 UU 自适应伴侣") {
                matched = nil
                names.removeAll()
            }
        }
        return Array(events.suffix(120).reversed())
    }
}

struct ProfileTransfer {
    let token = UUID().uuidString
    let url: URL
    let exporting: Bool
    let local: [DeviceConfig]
    let before: Data?
    let from: [DeviceConfig]
    let combined: [DeviceConfig]
    let changed: [String]

    static func portable(_ list: [DeviceConfig]) -> [DeviceConfig] {
        ProfileFile(format: 2, devices: list).mobile.map { d in
            var copy = d
            copy.uuComputer = d.kind == .computer ? false : nil
            return copy
        }
    }

    static func read(_ url: URL) throws -> Data? {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { return nil }
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard attrs.isRegularFile == true, (attrs.fileSize ?? Int.max) <= 4_194_304 else {
            throw DashboardError(tr("error.fileSize"))
        }
        return try Data(contentsOf: url)
    }

    static func decode(_ data: Data?) throws -> [DeviceConfig] {
        guard let data else { return [] }
        guard let file = try? JSONDecoder().decode(ProfileFile.self, from: data),
            file.format == nil || file.format == 1 || file.format == 2, !file.devices.isEmpty,
            file.devices.count <= 1000, file.mobile.count == file.devices.count,
            file.devices.allSatisfy({ d in
                d.name.count <= 255 && !d.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !d.name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            })
        else { throw DashboardError(tr("error.file")) }
        return file.mobile
    }

    init(url: URL, exporting: Bool, local: [DeviceConfig]) throws {
        self.url = url
        self.exporting = exporting
        self.local = local
        before = try Self.read(url)
        let remote = try Self.decode(before)
        let source = exporting ? Self.portable(local) : remote
        guard !source.isEmpty else {
            throw DashboardError(exporting ? tr("error.none") : tr("error.empty"))
        }
        var dest = exporting ? remote : local
        var names: [String] = []
        for row in source {
            if let index = dest.firstIndex(where: { $0.name == row.name }) {
                let old = dest[index]
                if old.width == row.width && old.height == row.height && old.kind == row.kind
                    && old.hiDPI == row.hiDPI && (row.platform == nil || old.platform == row.platform)
                    && old.inactiveKind == row.inactiveKind && old.alias == row.alias
                    && old.reference == row.reference && old.favorites == row.favorites
                {
                    continue
                }
                var next = row
                next.platform = next.platform ?? old.platform
                if !exporting { next.uuComputer = false }
                dest[index] = next
            } else {
                dest.append(row)
            }
            names.append(row.name)
        }
        from = source
        combined = dest
        changed = names
    }

    func verify(_ current: [DeviceConfig]) throws {
        guard current == local, try Self.read(url) == before else {
            throw DashboardError(tr("error.changed"))
        }
    }

    /// A selection refers only to the reviewed difference. No additional names can be injected.
    func selecting(_ names: [String]?) throws -> [DeviceConfig] {
        guard let names else { return combined }
        let keys = Set(names)
        guard !exporting, !keys.isEmpty, keys.count == names.count, keys.isSubset(of: Set(changed)) else {
            throw DashboardError(tr("error.changed"))
        }
        let before = Dictionary(local.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return combined.compactMap { keys.contains($0.name) ? $0 : before[$0.name] }
    }

    func export(backupIn folder: URL) throws {
        guard exporting, !changed.isEmpty else { return }
        guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) else {
            throw DashboardError(tr("error.folder"))
        }
        try verify(local)
        if let original = before {
            let backup = folder.appendingPathComponent(
                "Sync-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).json")
            try original.write(to: backup, options: .withoutOverwriting)
        }
        try ConfigStore.write(ProfileFile(format: 2, devices: combined), to: url)
    }
}
