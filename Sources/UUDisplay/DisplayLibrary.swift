import Foundation

struct PanelSpec: Codable {
    let id: String
    let name: String
    let kind: DeviceKind
    let platform: String
    let side: String
    let w: Int
    let h: Int
    let aliases: [String]
    let source: String

    var valid: Bool {
        FitReference(panel: id, w: w, h: h).valid && w >= h
            && (kind == .phone || kind == .tablet) && ["main", "inner", "outer"].contains(side)
            && ["ios", "android"].contains(platform)
            && !name.isEmpty && URL(string: source)?.scheme == "https"
    }
}

struct GenericRatio: Codable {
    let name: String
    let w: Int
    let h: Int
}

/// One offline catalog is used by native validation, the editor and the website generator.
struct DisplayLibrary: Codable {
    let version: Int
    let checked: String
    let panels: [PanelSpec]
    let ratios: [GenericRatio]

    static let bundled: Self = {
        let url = L10n.uiRoot.appendingPathComponent("catalog.json")
        if let bytes = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: bytes),
            value.version == 1, !value.panels.isEmpty, value.panels.allSatisfy(\.valid),
            Set(value.panels.map(\.id)).count == value.panels.count,
            value.ratios.allSatisfy({ FitReference(w: $0.w, h: $0.h).valid }) {
            return value
        }
        // A damaged optional library must not stop recovery, manual calibration or existing sessions.
        return Self(version: 1, checked: "", panels: [], ratios: [])
    }()

    func panel(_ id: String) -> PanelSpec? { panels.first { $0.id == id } }

    private func normalized(_ name: String) -> String {
        // Keep "+" to distinguish a Plus variant from the base model.
        name.lowercased().filter { $0.isNumber || $0.isLetter || $0 == "+" }
    }

    func matches(name: String, platform: String?) -> [PanelSpec] {
        let key = normalized(name)
        return panels.filter { panel in
            guard platform == nil || platform == "" || panel.platform == platform else { return false }
            return ([panel.name] + panel.aliases).contains { normalized($0) == key }
        }
    }
}

/// Public files are intentionally flat. They cannot carry a UU name, a physical display ID, or settings.
struct CommunityProfile: Codable, Equatable {
    enum Orientation: String, Codable { case landscape, portrait }
    enum Usage: String, Codable { case fit, reading, workspace, comfort }
    let schema: String
    let panel: String
    let orientation: Orientation
    let width: Int
    let height: Int
    let hiDPI: Bool
    let margin: Int
    let usage: Usage

    static let version = "screenfit.community/v1"
    static let keys: Set<String> = [
        "schema", "panel", "orientation", "width", "height", "hiDPI", "margin", "usage",
    ]

    func checked(in library: DisplayLibrary = .bundled) throws -> Self {
        guard schema == Self.version, let spec = library.panel(panel) else {
            throw DashboardError(tr("share.invalid"))
        }
        let landscape = orientation == .landscape
        let base = FitReference(panel: panel, w: landscape ? spec.w : spec.h,
                                h: landscape ? spec.h : spec.w, margin: margin)
        guard SavedDisplay(w: width, h: height, hd: hiDPI, reference: base).valid else {
            throw DashboardError(tr("share.invalid"))
        }
        return self
    }

    static func decode(_ data: Data) throws -> Self {
        // Count fields before decoding so duplicate keys cannot silently shadow a reviewed value.
        guard data.count <= 4096, let text = String(data: data, encoding: .utf8),
            text.filter({ $0 == ":" }).count == keys.count, !text.replacingOccurrences(of: "\\/", with: "/").contains("\\"),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            Set(object.keys) == keys,
            let value = try? JSONDecoder().decode(Self.self, from: data) else {
            throw DashboardError(tr("share.invalid"))
        }
        return try value.checked()
    }
}
