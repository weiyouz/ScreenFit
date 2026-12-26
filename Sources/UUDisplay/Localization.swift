import Foundation

/// Local UI only. The selected language never changes device matching, AX lookups, or exported files.
struct InterfaceLanguage: Codable, Equatable {
    let code: String
    let name: String
}

struct InterfaceStrings: Encodable {
    let code: String
    let choices: [InterfaceLanguage]
    let messages: [String: String]
}

enum L10n {
    private static let key = "ScreenFitLanguage"
    static let didChange = Notification.Name("ScreenFitLanguageDidChange")
    static let choices = [
        InterfaceLanguage(code: "zh-Hans", name: "简体中文"),
        InterfaceLanguage(code: "zh-Hant", name: "繁體中文"),
        InterfaceLanguage(code: "en", name: "English"),
        InterfaceLanguage(code: "ja", name: "日本語"),
        InterfaceLanguage(code: "ko", name: "한국어"),
        InterfaceLanguage(code: "de", name: "Deutsch"),
        InterfaceLanguage(code: "fr", name: "Français"),
        InterfaceLanguage(code: "es", name: "Español"),
    ]

    static func resolve(_ value: String, preferred: [String]) -> String {
        if choices.contains(where: { $0.code == value }) { return value }
        for language in preferred {
            let parts = language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
            guard let base = parts.first else { continue }
            if base == "zh" {
                if parts.contains("hans") { return "zh-Hans" }
                if parts.contains(where: { ["hant", "tw", "hk", "mo"].contains($0) }) { return "zh-Hant" }
                return "zh-Hans"
            }
            if let match = choices.first(where: { $0.code == base }) { return match.code }
        }
        return "en"
    }

    static var preference: String {
        let value = UserDefaults.standard.string(forKey: key) ?? "system"
        return choices.contains { $0.code == value } ? value : "system"
    }
    static var code: String { resolve(preference, preferred: Locale.preferredLanguages) }

    @discardableResult
    static func select(_ value: String) -> Bool {
        guard value == "system" || choices.contains(where: { $0.code == value }) else { return false }
        UserDefaults.standard.set(value, forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }

    static var uiRoot: URL {
        #if SCREENFIT_TESTS
        return URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENFIT_TEST_UI"]!, isDirectory: true)
        #else
        return (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("UI")
        #endif
    }

    private static let tables: [String: [String: String]] = {
        var tables = [String: [String: String]]()
        for language in choices {
            let url = uiRoot.appendingPathComponent("locales/\(language.code).json")
            if let data = try? Data(contentsOf: url),
                let values = try? JSONDecoder().decode([String: String].self, from: data)
            {
                tables[language.code] = values
            }
        }
        return tables
    }()

    static var interface: InterfaceStrings {
        let locale = code
        let strings = (tables["en"] ?? [:]).merging(tables[locale] ?? [:]) { _, value in value }
        return InterfaceStrings(code: locale, choices: choices, messages: strings)
    }

    /// Replace numbered slots from right to left. A device called "{1}" stays literal.
    private static let slots = try! NSRegularExpression(pattern: #"\{([0-9]+)\}"#)
    static func format(_ key: String, _ values: [String], locale: String) -> String {
        var text = tables[locale]?[key] ?? tables["en"]?[key] ?? key
        guard !values.isEmpty else { return text }
        let matches = slots.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for slot in matches.reversed() {
            if let r = Range(slot.range(at: 1), in: text), let n = Int(text[r]), values.indices.contains(n),
               let all = Range(slot.range, in: text) {
                text.replaceSubrange(all, with: values[n])
            }
        }
        return text
    }

    // Historical files have stable, Chinese event identifiers. Only known event text is translated.
    private static let logKeys: [String: String] = {
        var keys = [String: String]()
        for (id, value) in tables["zh-Hans"] ?? [:] where id.hasPrefix("event.") {
            keys[value] = id
        }
        return keys
    }()
    static func event(_ source: String) -> String {
        guard let id = logKeys[source] else { return source }
        return tr(id)
    }
}

func tr(_ key: String, _ values: String...) -> String {
    L10n.format(key, values, locale: L10n.code)
}

/// The connection state is a stable key. Translate lazily so a running session can switch languages.
struct SessionText: ExpressibleByStringLiteral, Equatable {
    let key: String
    let arguments: [String]
    init(stringLiteral value: String) { self.init(value) }
    init(_ key: String, _ arguments: String...) {
        self.key = key
        self.arguments = arguments
    }
    var text: String { L10n.format(key, arguments, locale: L10n.code) }
    var log: String { L10n.format(key, arguments, locale: "zh-Hans") }
}
