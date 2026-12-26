// A real off-screen WKWebView and the production bridge. The coordinator, AX and displays are fixtures.
// No settings, logs, display operations, permissions or UU sessions on the user's Mac are accessed here.
import AppKit
import Foundation
import WebKit

let sandbox = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let webFolder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let profileURL = sandbox.appendingPathComponent("profiles.json")
let displayName = "Tablet <A> & \"Home\""
let foldedName = "Fold Controller"
let incoming = "New Device <button>"

enum Log {
    static let url = sandbox.appendingPathComponent("state.log")
    static func info(_ text: String) {}
}
final class ConfigStore {
    static let shared = ConfigStore()
    static let dir = sandbox
    static let sharedFile: URL? = profileURL
    static let original = sandbox.appendingPathComponent("previous.json")
    var loadFailure = false
    static func write<T: Encodable>(_ data: T, to file: URL) throws {
        precondition(file.deletingLastPathComponent().standardizedFileURL.path == sandbox.standardizedFileURL.path)
        try JSONEncoder().encode(data).write(to: file, options: .atomic)
    }
}
struct UUDevice {
    let name: String
    let isComputerGroup: Bool
    let isSelf: Bool
    var platform = ""
}
enum UUReader {
    static func readDevices() -> [UUDevice]? { [
        UUDevice(name: "Private Computer", isComputerGroup: true, isSelf: false),
        UUDevice(name: "Self", isComputerGroup: false, isSelf: true),
        UUDevice(name: displayName, isComputerGroup: false, isSelf: false),
        UUDevice(name: incoming, isComputerGroup: false, isSelf: false, platform: "android")
    ] }
}
enum PhysicalDisplays {
    static let panel1 = NativeScreen(
        key: ScreenIdentity(id:1,uuid:UUID(),vendor:100,model:7,serial:0),
        label: "内建显示器",kind:.builtIn,
        mode: ScreenMode(width:1512,height:982,pixelsX:3024,pixelsY:1964,hz:120,modeID:1), x:0,y:0)
    static let panel2 = NativeScreen(
        key: ScreenIdentity(id:2,uuid:UUID(),vendor:200,model:8,serial:0),
        label: "4K <USB-C> & Studio",kind:.external,
        mode: ScreenMode(width:1920,height:1080,pixelsX:3840,pixelsY:2160,hz:59.94,modeID:2), x:1512,y:0)
    static let saved: NativeLayout? = NativeLayout(nonce:"fixture",screens:[panel1,panel2])
    static var pending: NativeLayout? = saved
    static func active(_ id: UInt32) -> Bool { false }
}
enum DisplayHardware {
    static func snapshot(_ id: UInt32) -> NativeScreen? { nil }
}
final class DisplayManager {
    static func onlineDisplays() -> [UInt32] { [] }
    static func isVirtual(_ id: UInt32) -> Bool { false }
    var current: DeviceConfig?
    var hasSession = true
    var screenID: UInt32? { nil }
}
private var calledAccess = false
func requestAccess() { calledAccess = true }
final class Coordinator {
    var settings: AppConfig
    var trusted=true, protected=true, hotkeyReady=true, original=false, matched=true, needsRetry=false
    var activeName: String? = displayName
    var phase = "session.fitted"
    var headline = "已适配", secondary = "", notice = "", screenText = "视频屏 #23"
    var retried=false, restored=false, reject=false
    let display=DisplayManager()
    init(_ rows: [DeviceConfig]) {
        settings=AppConfig(devices:rows,autoSelect:true)
        display.current=rows.first
    }
    var trialState: TrialState?
    var trialEdit: DeviceConfig?
    func beginTrial(_ device: DeviceConfig) -> Bool {
        guard matched, device.name == activeName, protected else { return false }
        trialState = TrialState(id: "example", remaining: 20, ready: false)
        trialEdit = device
        return true
    }
    func keepTrial(_ id: String) -> Bool {
        guard trialState?.id == id, trialState?.ready == true,
            let value = trialEdit, let pos = settings.devices.firstIndex(where: { $0.name == value.name })
        else { return false }
        settings.devices[pos] = value
        cancelTrial()
        return true
    }
    func cancelTrial() { trialState = nil; trialEdit = nil }
    func retry() { retried=true }
    func restorePhysical() { restored=true }
    func change(_ edit: (inout AppConfig) -> Void) -> Bool {
        if reject { return false }
        edit(&settings)
        return true
    }
}

struct Failure: Error, CustomStringConvertible {
    var description: String
    init(_ text: String) { description=text }
}
func verify(_ ok: Bool, _ text: String) throws {
    if !ok { throw Failure(text) }
}
func mustFail(_ title: String, _ block: () throws -> Void) throws {
    do { try block() } catch { return }
    throw Failure("Expected rejection: \(title)")
}

@MainActor
final class Suite {
    let rows: [DeviceConfig] = [
        DeviceConfig(name: displayName,kind:.tablet,width:3008,height:2008,platform:"android"),
        DeviceConfig(name:"Tablet B",kind:.tablet,width:2880,height:1800,platform:"android"),
        DeviceConfig(name:"Small Tablet",kind:.tablet,width:2316,height:1512,platform:"ios"),
        DeviceConfig(name:"Large Tablet",kind:.tablet,width:2360,height:1640,platform:"ios"),
        DeviceConfig(name:foldedName,kind:.phone,width:2480,height:1980,platform:"android")
    ]
    lazy var c=Coordinator(rows)
    lazy var api=DashboardService(c)
    var host: DashboardHost!
    var window: NSWindow!

    func validateLibrary() throws {
        let lib = DisplayLibrary.bundled
        if let fixture = ProcessInfo.processInfo.environment["SCREENFIT_TEST_PRESETS"] {
            let data = try Data(contentsOf: URL(fileURLWithPath: fixture))
            let profiles = data.split(separator: 10)
            try verify(!profiles.isEmpty, "empty website profile suite")
            for bytes in profiles {
                let value = try CommunityProfile.decode(Data(bytes))
                try verify(try CommunityProfile.decode(JSONEncoder().encode(value)) == value,
                           "website profile round trip \(value.panel)")
            }
            print("PASS \(profiles.count) website presets imported and re-encoded in Swift")
        }
        try verify(lib.panels.count >= 17 && lib.ratios.count >= 4, "bundled library")
        try verify(lib.matches(name: "Pad", platform: "android").isEmpty, "ambiguous generic name")
        try verify(lib.matches(name: "Find N6", platform: "android").count == 2, "fold needs an explicit panel")
        try verify(lib.matches(name: "iPad mini 7", platform: "android").isEmpty, "platform mismatch")
        try verify(lib.matches(name: "XIAOMI Pad 7S Pro", platform: nil).first?.h == 2136, "exact model name")
        try verify(lib.matches(name: "Galaxy Tab S10", platform: "android").isEmpty, "Plus is significant")
        for panel in lib.panels {
            for orient in [CommunityProfile.Orientation.landscape, .portrait] {
                for pad in FitReference.margins {
                    let w = orient == .landscape ? panel.w : panel.h
                    let h = orient == .landscape ? panel.h : panel.w
                    let value = CommunityProfile(schema: CommunityProfile.version, panel: panel.id, orientation: orient,
                        width: w, height: Int((Double(h) * (1 - Double(pad) / 50) / 2).rounded()) * 2,
                        hiDPI: true, margin: pad, usage: .comfort)
                    let exported = try JSONEncoder().encode(value)
                    try verify(try CommunityProfile.decode(exported) == value, "public round trip \(panel.id)")
                }
            }
        }
        let valid = #"{"schema":"screenfit.community/v1","panel":"oppo-find-n6-inner","orientation":"landscape","width":2480,"height":1978,"hiDPI":true,"margin":6,"usage":"comfort"}"#
        _ = try CommunityProfile.decode(Data(valid.utf8))
        for bad in [
            valid.replacingOccurrences(of: "2480", with: "2481"),
            valid.replacingOccurrences(of: "2480", with: "999999999"),
            valid.replacingOccurrences(of: "1978", with: "1280"),
            valid.replacingOccurrences(of: "v1", with: "v2"),
            valid.replacingOccurrences(of: "inner", with: "unknown"),
            valid.replacingOccurrences(of: "true", with: "1"),
            valid.replacingOccurrences(of: "{", with: #"{"name":"private","#),
            valid.replacingOccurrences(of: "{", with: #"{"autoSelect":true,"command":"ignored","#),
            valid.replacingOccurrences(of: "{", with: #"{"width":4000,"#),
            valid + String(repeating: " ", count: 4100),
        ] { try mustFail("public validation") { _ = try CommunityProfile.decode(Data(bad.utf8)) } }
        let before = rows
        var edited = before[0]
        edited.alias = "My private tablet"
        edited.reference = FitReference(w: edited.width, h: edited.height, margin: 0)
        edited.favorites = [SavedDisplay(w: edited.width, h: edited.height, hd: true, reference: edited.reference!)]
        var paused = before[1]
        paused.kind = .computer
        paused.inactiveKind = .tablet
        paused.uuComputer = false
        let localFile = sandbox.appendingPathComponent("private-v2.json")
        let v2 = ProfileFile(format: 2, devices: [edited, paused])
        try ConfigStore.write(v2, to: localFile)
        let bytes = try Data(contentsOf: localFile)
        try mustFail("no private files in community") { _ = try CommunityProfile.decode(bytes) }
        try mustFail("no public files in local import") { _ = try ProfileTransfer.decode(Data(valid.utf8)) }
        try verify(try ProfileTransfer.decode(bytes) == [edited, paused], "v2 private fields")
        let plan = try ProfileTransfer(url: localFile, exporting: false, local: before)
        let selected = try plan.selecting([edited.name])
        try verify(selected[0].alias == edited.alias && selected[1] == before[1], "selective import")
        try mustFail("extra device") { _ = try plan.selecting(["unknown"]) }
        try mustFail("empty selection") { _ = try plan.selecting([]) }
        try mustFail("duplicate selection") { _ = try plan.selecting([edited.name, edited.name]) }
        try verify(edited.sameScreen(as: rows[0]) && edited != rows[0], "cosmetic change must not rebuild screen")
        try verify(try ProfileTransfer.decode(Data(#"{"devices":[{"name":"Old","kind":"phone","width":1080,"height":820,"hiDPI":true}]}"#.utf8)).count == 1, "unversioned profile")
        edited.alias = String(repeating: "Z", count: 65)
        try mustFail("bad alias") { _ = try ProfileTransfer.decode(JSONEncoder().encode(ProfileFile(format:2,devices:[edited]))) }
        let archiveFolder = sandbox.appendingPathComponent("isolated-backups")
        for i in 1...12 {
            edited.alias = "Snapshot \(i)"
            try ProfileArchive.save([edited, paused], in: archiveFolder)
        }
        let kept = ProfileArchive.list(in: archiveFolder)
        try verify(kept.count == 10 && kept.allSatisfy { $0.count == 2 }, "backup rotation")
        try verify(try ProfileTransfer.decode(ProfileTransfer.read(archiveFolder.appendingPathComponent(kept[0].id))).first?.alias == edited.alias, "latest backed-up version")
        try mustFail("app files protected") { try ProfileArchive.checkDestination(sandbox.appendingPathComponent("config.json")) }
        print("PASS \(lib.panels.count) panels, four margins, rotation, public allowlist, v1/v2, backups, profile selection")
    }

    func previewWorkflow() async throws {
        let start = c.settings.devices
        for step in ["escape", "timeout", "keep", "dispose"] {
            try await click("#rows tr[data-id=dev1]")
            try await click("[data-action=preset][data-id='\(step == "dispose" ? 1 : 0)']")
            try await waitFor("!$('trialButton').hidden")
            try await click("#trialButton")
            try verify(c.trialState == nil, "no trial before review")
            try await click("[data-action=startTrial]")
            try await waitFor("$('keepDisplay').disabled && $('trialClock').textContent.includes('20')")
            if step == "dispose" {
                close()
                try verify(c.trialState == nil, "window closing cancels trial")
                c.settings.devices = start
                try await open(DashboardService(c, syncFile: nil))
                break
            }
            try verify(c.settings.devices == start, "trial must not save")
            if step == "timeout" {
                c.cancelTrial()
                _ = try await js("poll(true)")
            } else if step == "escape" {
                _ = try await js("document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))")
            } else {
                c.trialState = TrialState(id: "example", remaining: 16, ready: true)
                _ = try await js("poll(true)")
                try await waitFor("!$('keepDisplay').disabled")
                try await snap("trial")
                try await click("#keepDisplay")
                try verify(c.settings.devices[0].width < start[0].width, "explicit keep in UI")
            }
            try await waitFor("$('drawer').hidden && !busy && !s.trial && !testErrors.length")
        }
        print("PASS WebKit trial review, verification, Escape, timeout, keep, window disposal")
    }

    func libraryWorkflow() async throws {
        try await click("nav [data-id=sync]")
        try await click("#content [data-action=manual]")
        _ = try await js("$('manualName').value = 'Find N6'")
        try await click("#confirm")
        try await waitFor("draft.manual && draft.d.suggestions.length === 2 && !draft.d.panel && $('confirm').disabled")
        _ = try await js("const picker=$('spec');picker.value='oppo-find-n6-inner';picker.dispatchEvent(new Event('change',{bubbles:true}))")
        try await waitFor("draft.d.w===2480 && draft.d.h===2248 && draft.d.kind==='phone'")
        try await click("[data-action=pad][data-id='6']")
        try await waitFor("draft.d.h===1978 && draft.d.pad===6")
        try await click("#bookmark")
        try await snap("library")
        try await click("[data-action=orientation][data-id=portrait]")
        try await waitFor("draft.d.w===2248 && draft.d.h===2182")
        try await click("[data-action=useFavorite]")
        try await waitFor("draft.d.h===1978 && draft.d.pad===6")
        _ = try await js("const a=$('alias');a.value='Private <name>';a.dispatchEvent(new Event('input',{bubbles:true}))")
        try await click("#showShare")
        let value = try await js("return $('publicFields').textContent")
        let profile = try CommunityProfile.decode(Data(value.utf8))
        try verify(profile.margin == 6 && !value.contains("Private") && !value.contains("Find N6"), "shared field isolation")
        try await snap("public-preview")
        try await click("[data-action=backToEdit]")
        try await click("#confirm")
        try verify(c.settings.devices.last?.alias == "Private <name>" && c.settings.devices.last?.favorites?.count == 1, "model metadata saved")
        try await click("nav [data-id=devices]")
        try await waitFor("s.rows.at(-1).reference.margin===6 && !query('#rows name')")
        try await click("#rows tbody tr:last-child")
        try await waitFor("$('spec').value==='oppo-find-n6-inner' && $('alias').value==='Private <name>'")
        _ = try await js("const picker=$('spec');picker.value='16∶10';picker.dispatchEvent(new Event('change',{bubbles:true}))")
        try await waitFor("draft.d.w===2560 && draft.d.h===1600 && $('showShare').disabled")
        _ = try await js("importShare(\(value))")
        try await waitFor("$('spec').value==='oppo-find-n6-inner' && draft.d.h===1978")
        try await click("#drawer .iconBtn")
        try await click("nav [data-id=sync]")
        try await click("#content [data-action=manual]")
        _ = try await js("$('manualName').value='iPad mini 7'")
        try await click("#confirm")
        try await waitFor("draft.d.w===2266 && draft.d.h===1488 && draft.d.panel==='apple-ipad-mini-a17'")
        try await click("#drawer .iconBtn")
        try verify(c.settings.devices.count == rows.count + 1, "draft cancelled")
        try await waitFor("testErrors.length===0")
        print("PASS real catalog editor, ambiguity, model suggestion, orientation, 6% inset, favorite, public preview, manual add")
    }


    func firstTests() throws {
        let d = rows[0]
        var edit=DisplayEdit(d)
        edit.w=319
        try mustFail("size bounds") { _=try edit.applying(to:d) }
        edit.w=541
        try mustFail("odd HiDPI") { _=try edit.applying(to:d) }
        edit.hd=false
        try verify(try edit.applying(to:d).width==541, "one-to-one size")
        edit.on=false
        let paused=try edit.applying(to:d)
        try verify(paused.kind == .computer && paused.width==d.width, "pause keeps stored dimensions")
        try ConfigStore.write(ProfileFile(format:1,devices:[rows[1]]),to:profileURL)
        let planned=try ProfileTransfer(url:profileURL,exporting:true,local:rows)
        try verify(planned.changed.count==4,"merge only changed items")
        try Data("bad data".utf8).write(to:profileURL)
        try mustFail("concurrent write") { try planned.export(backupIn:sandbox) }
        try mustFail("corrupt destination") { _=try ProfileTransfer(url:profileURL,exporting:true,local:rows) }
        try ConfigStore.write(ProfileFile(format:1,devices:[rows[1]]),to:profileURL)
        let valid=try ProfileTransfer(url:profileURL,exporting:true,local:rows)
        try valid.export(backupIn:sandbox)
        try verify(try ProfileTransfer.decode(ProfileTransfer.read(profileURL)).count==5,"export")
        let backups=try FileManager.default.contentsOfDirectory(atPath:sandbox.path).filter { $0.hasPrefix("Sync-") }
        try verify(!backups.isEmpty,"backup before merge")
        let fixture = """
        [2026-12-26T03:00:00Z] 启动 ScreenFit
        [2026-12-26T03:00:01Z] 被控详情已匹配 \(displayName)
        [2026-12-26T03:00:03Z] ✅ 已创建虚拟屏 #23 \(displayName) 3008×2008 高清
        [2026-12-26T03:00:05Z] 已核实 UU 正在传输 #23 · 3008×2008 高清
        [2026-12-26T03:01:00Z] 已恢复 V104（远程结束）
        [2026-12-26T03:01:04Z] 已恢复原屏（远程结束）· 2 块原屏
        [2026-12-26T03:01:10Z] 多台设备正在控制
        """
        try Data(fixture.utf8).write(to:Log.url)
        let records=DashboardHistory.recent(from:Log.url)
        try verify(records.count==4 && records[1].who=="2 块原屏" && records[2].who=="HDP-V104" && records.last?.who==displayName && records.first?.type=="warn","history parsing")
        var style=DisplayStyle(rows[4])
        style.insets=true
        style.frame=[2480,2250]
        style.skin="dusk"
        try ConfigStore.write([foldedName:style], to:sandbox.appendingPathComponent("DeviceAppearance.json"))
        print("PASS dimensions, disabled profile, transfer, changed or damaged file, backups, log parsing")
    }
    func js(_ code:String) async throws -> String {
        let result = try await host.web.evaluateJavaScript("String((() => { \(code) })())")
        return result as? String ?? ""
    }
    func waitFor(_ condition: String, attempts:Int=65) async throws {
        for _ in 0..<attempts {
            if (try? await js("return Boolean(\(condition))")) == "true" { return }
            try await Task.sleep(nanoseconds:75_000_000)
        }
        let body = (try? await js("return JSON.stringify([document.hidden,typeof poll,typeof render,typeof s, window.testErrors,document.body.innerText.slice(0,400)])")) ?? ""
        throw Failure("timeout \(condition)\n\(body)")
    }
    func click(_ selector: String) async throws {
        let json=String(decoding:try JSONEncoder().encode(selector),as:UTF8.self)
        try await waitFor("document.querySelector(\(json)) && !document.querySelector(\(json)).disabled && !busy")
        _ = try await js("document.querySelector(\(json)).click()")
        try await waitFor("!busy")
    }
    func snap(_ label:String) async throws {
        guard CommandLine.arguments.count>3 else { return }
        _ = try await js("document.getAnimations().forEach(a=>a.finish());return true")
        try await Task.sleep(nanoseconds:230_000_000)
        let image=try await host.web.takeSnapshot(configuration:nil)
        let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[3]).appendingPathComponent(label+".png"))
    }
    func open(_ service: DashboardService) async throws {
        let rect=NSRect(x:0,y:0,width:1240,height:805)
        let win=NSWindow(contentRect:rect,styleMask:[.borderless],backing:.buffered,defer:false)
        win.setFrameOrigin(NSPoint(x:-20000,y:-20000))
        win.ignoresMouseEvents=true
        win.isReleasedWhenClosed=false
        window=win
        host=DashboardHost(frame:rect,page:webFolder.appendingPathComponent("index.html"),service:service)
        let errors = WKUserScript(source: """
        window.testErrors=[];
        addEventListener('error', e=>testErrors.push(String(e.message||e.target?.src)+' @'+e.lineno),true);
        addEventListener('unhandledrejection', e=>testErrors.push(String(e.reason)));
        addEventListener('securitypolicyviolation', e=>testErrors.push(e.violatedDirective));
        """, injectionTime:.atDocumentStart, forMainFrameOnly:true)
        host.web.configuration.userContentController.addUserScript(errors)
        host.start(in:win)
        win.orderBack(nil)
        try await waitFor("document.querySelectorAll('#rows tbody tr').length===cCount".replacingOccurrences(of:"cCount",with:String(c.settings.devices.count)))
    }
    func close() {
        host?.dispose()
        window?.orderOut(nil)
        host=nil
        window=nil
    }
    func changeLanguage(_ code: String) async throws {
        try await click("nav [data-id=local]")
        _ = try await js("""
            const picker = document.getElementById('language');
            picker.value = '\(code)';
            picker.dispatchEvent(new Event('change', {bubbles:true}));
            """)
        try await waitFor("!busy && s.language === '\(code)' && $('language').value === '\(code)'")
        let effective = L10n.code
        try verify(L10n.preference == code, "language preference was not saved")
        try await waitFor("document.documentElement.lang === '\(effective)' && language.code === '\(effective)'")
    }

    func checkLanguages() async throws {
        try verify(L10n.resolve("system", preferred: ["zh-MO"]) == "zh-Hant", "traditional Chinese fallback")
        try verify(L10n.resolve("system", preferred: ["zh-Hans-HK"]) == "zh-Hans", "explicit script wins")
        try verify(L10n.resolve("system", preferred: ["xx", "de-CH"]) == "de", "second system language")
        try verify(L10n.resolve("system", preferred: ["xx"]) == "en", "English fallback")
        try verify(!L10n.select("../en") && L10n.preference == "zh-Hans", "invalid language")
        let before = c.settings.devices
        for lang in L10n.choices {
            let code = lang.code
            try await changeLanguage(code)
            let header = try await js("return query('#header h1').textContent")
            try verify(header == tr("nav.local") && header != "nav.local", "localized host")
            try verify(tr("device.displayCount", "A <345> {1}", "4").contains("A <345> {1}"), "slot recursion")
            if ["zh-Hant", "en", "fr"].contains(code) { try await snap("settings-\(code)") }
            for page in ["auto", "sync", "logs", "devices"] {
                try await click("nav [data-id=\(page)]")
                try await waitFor("view.page === '\(page)'")
                try await waitFor("testErrors.length===0")
                try await waitFor("document.querySelector('main').scrollWidth <= document.querySelector('main').clientWidth+1")
            }
            let title = try await js("return query('#hero h2').textContent")
            try verify(title == displayName, "language changed a device name")
            if ["de", "en", "ja", "es"].contains(code) { try await snap("devices-\(code)") }
            try await click("#rows tr[data-id=dev1]")
            try await waitFor("query('#drawerTitle').textContent === s.activeName && !query('#drawer a')")
            _ = try await js("const el=$('w');el.value='3';el.dispatchEvent(new Event('input',{bubbles:true}))")
            try await waitFor("$('confirm').disabled && $('invalid').innerText === t('editor.range')")
            if ["fr", "de"].contains(code) { try await snap("editor-\(code)") }
            try await click("#drawer .iconBtn")
            try verify(c.settings.devices == before, "language switch changed stored profiles")
        }
        window.setContentSize(NSSize(width: 760, height: 540))
        try await waitFor("innerWidth === 760")
        for lang in L10n.choices {
            try await changeLanguage(lang.code)
            for page in ["local", "devices", "auto", "sync", "logs"] {
                try await click("nav [data-id=\(page)]")
                let issues = try await js("""
                    return all('main button:not(.sw), .heroTools button').filter(b =>
                      b.offsetWidth > 0 && b.scrollWidth > b.clientWidth + 2
                    ).map(b=>b.innerText).join(' / ')
                    """)
                try verify(issues.isEmpty, "Button overflow \(lang.code) \(page) \(issues)")
                try await waitFor("query('main').scrollWidth <= query('main').clientWidth + 1")
            }
        }
        try await changeLanguage("system")
        try await changeLanguage("de")
        try await click("nav [data-id=devices]")
        print("PASS all \(L10n.choices.count) locales, system selection, localized pages, draft validation, names and profile isolation")
    }

    /// Render the actual app using public model names and simulated connections only.
    func renderExamples() async throws {
        let wide = DeviceConfig(name: "iPad Air 11″", kind: .tablet, width: 2360, height: 1640, platform: "ios")
        c.settings.devices = [
            wide,
            DeviceConfig(name: "Galaxy Tab S10+", kind: .tablet, width: 2800, height: 1752, platform: "android"),
            DeviceConfig(name: "OnePlus Pad 3", kind: .tablet, width: 3392, height: 2400, platform: "android"),
            DeviceConfig(name: "iPad mini", kind: .tablet, width: 2266, height: 1488, platform: "ios"),
            DeviceConfig(name: "Galaxy Z Fold7", kind: .phone, width: 2184, height: 1968, platform: "android"),
        ]
        c.activeName = wide.name
        c.display.current = wide
        c.display.hasSession = true
        try await open(DashboardService(c, syncFile: nil))
        defer { close() }
        for code in L10n.choices.map(\.code) {
            for theme in ["light", "dark"] {
                try await changeLanguage(code)
                try await click("[data-action=appearance][data-id=\(theme)]")
                try await click("nav [data-id=devices]")
                try await waitFor("testErrors.length===0 && query('#hero h2').innerText===s.activeName")
                _ = try await js("document.activeElement.blur()")
                try await snap(code + "-" + theme)
            }
        }
        print("PASS off-screen examples rendered with simulated data")
    }


    func run() async throws {
        if ProcessInfo.processInfo.environment["SCREENFIT_SITE_EXAMPLES"] == "1" {
            return try await renderExamples()
        }
        L10n.select("zh-Hans")
        try validateLibrary()
        try firstTests()
        try await open(api)
        defer { close() }
        try await waitFor("document.title==='ScreenFit' && document.querySelector('.brand').innerText.trim()==='ScreenFit'")
        try await waitFor("document.querySelector('#hero').innerText.includes('ScreenFit · ')")
        try await waitFor("document.querySelector('#hero h2').textContent===s.activeName")
        try await waitFor("!document.querySelector('#hero a') && document.querySelector('#hero').innerText.includes('1504')")
        try await snap("home")
        try await click("#rows tr[data-id=dev5]")
        try await waitFor("document.querySelector('[data-action=pad][aria-pressed=true]').textContent==='6%'")
        try await snap("fold")
        try await click("[data-action=pad][data-id='0']")
        try await waitFor("document.querySelector('#h').value==='2250'")
        try await click("[data-action=close].iconBtn")
        try verify(c.settings.devices==rows, "cancel changed device")
        try await click("#rows tr[data-id=dev1]")
        _ = try await js("const el=document.querySelector('#w'); el.value='3007'; el.dispatchEvent(new Event('input',{bubbles:true}))")
        try await waitFor("document.getElementById('confirm').disabled")
        c.screenText="视频屏 #24"
        _ = try await js("poll(true)")
        try await waitFor("s.video.includes('24')")
        try await waitFor("document.getElementById('w').value==='3007' && document.getElementById('confirm').disabled")
        try await click("[data-action=preset][data-id='2']")
        try await click("#confirm")
        try verify(c.settings.devices[0].width>3008,"saving preset")
        try await click("#rows tr[data-id=dev1]")
        try await click("[data-action=preset][data-id='1']")
        try await click("#confirm")
        try verify(c.settings.devices[0].width==3008, "stable standard preset")
        try await click("#rows tr[data-id=dev2] [role=switch]")
        try verify(c.settings.devices[1].kind == .computer, "profile off")
        try await click("#rows tr[data-id=dev2] [role=switch]")
        try verify(c.settings.devices[1].kind == .tablet, "profile on")
        print("PASS real WebKit bridge, escaping, presets, draft retention, cancellation, per-device toggle")
        try await click("[data-action=add]")
        try await waitFor("document.querySelectorAll('.listPick').length===1")
        try await click(".listPick")
        try await waitFor("document.querySelector('#confirm').disabled")
        _ = try await js("for (const [id,val] of [['w',2560],['h',1600]]){let el=document.getElementById(id);el.value=val;el.dispatchEvent(new Event('input',{bubbles:true}))}")
        try await click("#confirm")
        try verify(c.settings.devices.last?.name==incoming, "real add request")
        try await click("nav [data-id=sync]")
        try await waitFor("remote.ready")
        try await snap("sync")
        try await click("[data-action=syncOut]")
        try await click("#confirm")
        try verify(try ProfileTransfer.decode(ProfileTransfer.read(profileURL)).count==6,"UI export")
        try await click("nav [data-id=logs]")
        try await waitFor("document.querySelectorAll('.changes tbody tr').length===4")
        try await click("[data-action=logsFilter][data-id=match]")
        try await waitFor("document.querySelectorAll('.changes tbody tr').length===1")
        try await click("nav [data-id=auto]")
        try await click("#content [data-key=expand]")
        try verify(!c.settings.autoExpand,"auto expand toggle")
        try await click("#content [data-key=select]")
        try await click("#content [data-key=select]")
        try verify(!c.settings.autoSelect, "automatic display selection requires confirmation")
        try await click("#confirm")
        try verify(c.settings.autoSelect, "selection enabled")
        try await waitFor("document.querySelector('#content').innerText.includes('多屏自动选屏') && !document.querySelector('#content').innerText.includes('V104')")
        try await snap("automation")
        try await click("#content [data-key=multiple]")
        try await waitFor("document.querySelector('#drawer').innerText.includes('所有已识别') && !document.querySelector('#drawer usb-c')")
        try verify(!c.settings.allowsMultiple, "multiple requires separate confirmation")
        try await click("#drawer .iconBtn")
        try verify(!c.settings.allowsMultiple, "cancel multiple")
        try await click("#content [data-key=multiple]")
        try await click("#confirm")
        try verify(c.settings.allowsMultiple, "multiple confirmed")
        try await click("#content [data-key=multiple]")
        try verify(!c.settings.allowsMultiple, "multiple disabled")
        try await click("nav [data-id=devices]")
        try await click("[data-action=retry]")
        try await click("[data-action=restore]")
        try verify(c.retried && c.restored,"native commands")
        try await click("nav [data-id=local]")
        try await click("[data-action=appearance][data-id=dark]")
        try await waitFor("document.documentElement.dataset.theme==='dark'")
        try await waitFor("document.querySelector('#content').innerText.includes('内建屏 · 主屏') && document.querySelector('#content').innerText.includes('4K <USB-C> & Studio') && document.querySelector('#content').innerText.includes('暂时切离') && !document.querySelector('#content usb-c')")
        try await snap("settings")
        try await click("[data-action=appearance][data-id=system]")
        try await click("nav [data-id=devices]")
        c.matched=false
        c.trusted=false
        c.headline="需要设备控制权限"
        _ = try await js("poll(true)")
        try await click("[data-action=requestAccess]")
        try verify(calledAccess,"request access")
        print("PASS discovery, add, Sync, history filters, settings, confirmations, restore, retry, theme, permissions")
        try await waitFor("testErrors.length===0")
        close()
        c.trusted=true
        c.matched=true
        c.settings.devices=rows
        try await open(DashboardService(c,syncFile:nil))
        try await click("nav [data-id=sync]")
        try await waitFor("document.querySelector('#header').innerText.includes('导入文件') && !document.body.innerText.includes('Sync')")
        try await click("nav [data-id=devices]")
        try await previewWorkflow()
        try await libraryWorkflow()
        try await checkLanguages()
        window.setContentSize(NSSize(width:760,height:540))
        try await Task.sleep(nanoseconds:300_000_000)
        try await waitFor("document.querySelector('#hero').scrollWidth<=document.querySelector('#hero').clientWidth+1")
        try await snap("compact")
        try await waitFor("testErrors.length===0")
        print("PASS file edition, compact Mac window, no hardware control")
    }
}

@main
struct DashboardTest {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await Suite().run(); exit(0) }
            catch { print("FAIL",error);exit(1) }
        }
        app.run()
    }
}
