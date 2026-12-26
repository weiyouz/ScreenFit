// Validate the exact files going into the app, and generate macOS permission strings.
import Foundation

func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data(("ScreenFit localization error — " + reason + "\n").utf8))
    exit(1)
}
let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let source = root.appendingPathComponent("Sources/UUDisplay")
let bundle = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
let folder = (bundle ?? source).appendingPathComponent("UI/locales")
let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "json" }
func matches(_ pattern: String, _ string: String, group: Int = 0) -> [String] {
    let regex = try! NSRegularExpression(pattern: pattern)
    return regex.matches(in: string, range: NSRange(string.startIndex..., in: string)).compactMap {
        Range($0.range(at: group), in: string).map { String(string[$0]) }
    }
}
let declarations = try String(contentsOf: source.appendingPathComponent("Localization.swift"), encoding: .utf8)
let codes = matches(#"InterfaceLanguage\(code: "([a-zA-Z-]+)""#, declarations, group: 1)
guard codes.count == files.count, Set(codes) == Set(files.map { $0.deletingPathExtension().lastPathComponent }),
    codes.contains("en"), codes.contains("zh-Hans") else { fail("Locale list and JSON files disagree") }
func read(_ url: URL) throws -> [String: String] {
    let bytes = try Data(contentsOf: url)
    let values = try JSONDecoder().decode([String: String].self, from: bytes)
    let raw = String(decoding: bytes, as: UTF8.self)
    if matches(#""[a-zA-Z][a-zA-Z0-9._-]*"\s*:"#, raw).count != values.count {
        fail("\(url.lastPathComponent) contains duplicate or invalid keys")
    }
    return values
}
let reference = try read(folder.appendingPathComponent("en.json"))
for file in files {
    let code = file.deletingPathExtension().lastPathComponent
    let strings = try read(file)
    let missing = Set(strings.keys).symmetricDifference(reference.keys)
    guard missing.isEmpty else { fail("\(code) inconsistent keys \(missing.sorted())") }
    for (id, value) in strings {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || value.rangeOfCharacter(from: CharacterSet(charactersIn: "<>\"&").union(.controlCharacters)) != nil {
            fail("\(code) \(id) must be plain text with typographic quotation marks")
        }
        if matches(#"\{[0-9]+\}"#, value).sorted() != matches(#"\{[0-9]+\}"#, reference[id]!).sorted()
            || value.replacingOccurrences(of: #"\{[0-9]+\}"#, with: "", options: .regularExpression)
                .contains(where: { $0 == "{" || $0 == "}" }) {
            fail("\(code) \(id) inconsistent placeholders")
        }
    }
    if let bundle {
        let dir = bundle.appendingPathComponent("\(code).lproj")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let usage = strings["menu.permission"] else { fail("Missing accessibility description") }
        let plist = ["CFBundleDisplayName": "ScreenFit", "NSAccessibilityUsageDescription": usage]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try data.write(to: dir.appendingPathComponent("InfoPlist.strings"), options: .atomic)
    }
}
for path in try fm.subpathsOfDirectory(atPath: source.path) where path.hasSuffix(".js") || path.hasSuffix(".swift") {
    let contents = try String(contentsOf: source.appendingPathComponent(path), encoding: .utf8)
    let calls = matches(#"\b(?:t|tr|SessionText)\(\s*["']([a-zA-Z][a-zA-Z0-9._-]*)["']"#, contents, group: 1)
    let states = path == "Coordinator.swift" || path == "UI/views.js" ? matches(#"["']((?:event|session)\.[a-zA-Z]+)["']"#, contents, group: 1) : []
    for id in calls + states where reference[id] == nil { fail("\(path) unknown key \(id)") }
}
print("ScreenFit — \(files.count) languages, \(reference.count) messages each")
