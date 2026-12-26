import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

struct PhysicalReport: Codable, Equatable {
    var label: String
    var w: Int
    var h: Int
    var desktopW: Int
    var desktopH: Int
    var hz: Double
    var kind: String
    var primary: Bool
    var online: Bool
    var suspended: Bool

    static func screens() -> [PhysicalReport] {
        let suspended = PhysicalDisplays.pending
        let prior = suspended ?? PhysicalDisplays.saved
        let current = DisplayManager.onlineDisplays().compactMap(DisplayHardware.snapshot)
        let order = prior?.screens ?? []
        let panels =
            order
            + current.filter { currentPanel in
                !order.contains(where: { $0.key.matches(currentPanel.key) })
            }
        return panels.map { original in
            let live = current.first { original.key.matches($0.key) }
            let report = live ?? original
            let temporary = suspended?.screens.contains(where: { $0.key == original.key }) == true
            return PhysicalReport(
                label: report.label == "内建显示器" ? tr("local.builtin") : report.label, w: report.mode.pixelsX, h: report.mode.pixelsY,
                desktopW: report.mode.width, desktopH: report.mode.height, hz: report.mode.hz,
                kind: report.kind.rawValue, primary: original.isPrimary,
                online: live.map { PhysicalDisplays.active($0.id) } == true, suspended: temporary)
        }
    }
}

struct DashboardState: Encodable {
    let language: String
    let phase: String
    let trial: TrialState?
    let version: String
    let appearance: String
    let sync: Bool
    let devices: [DeviceEntry]
    let auto: Bool
    let expand: Bool
    let select: Bool
    let multiple: Bool
    let trusted: Bool
    let ready: Bool
    let hotkey: Bool
    let original: Bool
    let matched: Bool
    let activeName: String?
    let currentName: String?
    let hz: Double?
    let headline: String
    let secondary: String
    let notice: String
    let video: String
    let needsRetry: Bool
    let hasSession: Bool
    let physical: [PhysicalReport]
    let canWrite: Bool
}

struct DashboardReply: Encodable {
    var library: DisplayLibrary?
    var share: CommunityProfile?
    var archives: [ArchiveEntry]?
    var strings: InterfaceStrings?
    var state: DashboardState?
    var rows: [DeviceEntry]?
    var events: [DashboardEvent]?
    var changed: [String]?
    var token: String?
    var message: String?
    var cancelled: Bool?
    var stamp: String?
}

@MainActor
protocol DashboardServing: AnyObject {
    func endPreview()
    func perform(
        _ req: DashboardRequest, window: NSWindow, reply: @escaping (Result<DashboardReply, Error>) -> Void)
}

final class DashboardService: DashboardServing {
    private let coordinator: Coordinator
    private let syncFile: URL?
    private let styleURL: URL
    private var styles: [String: DisplayStyle]
    private var candidates: [String: DeviceConfig] = [:]
    private var plan: ProfileTransfer?
    private let io = DispatchQueue(label: "uuadaptive.profile-work", qos: .userInitiated)
    private var lastHistoryStamp: String?
    private var lastHistory: [DashboardEvent] = []
    private var readingDevices = false

    init(_ coordinator: Coordinator, syncFile: URL? = ConfigStore.sharedFile, styleURL: URL? = nil) {
        self.coordinator = coordinator
        self.syncFile = syncFile
        self.styleURL = styleURL ?? ConfigStore.dir.appendingPathComponent("DeviceAppearance.json")
        styles =
            ((try? JSONDecoder().decode([String: DisplayStyle].self, from: Data(contentsOf: self.styleURL))) ?? [:])
            .filter { $0.value.valid }
    }

    private func snapshot() -> DashboardState {
        let c = coordinator
        let sorted = c.settings.devices.enumerated().sorted {
            (styles[$0.element.name]?.rank ?? 1000, $0.offset) < (styles[$1.element.name]?.rank ?? 1000, $1.offset)
        }
        let currentHz = c.display.screenID.flatMap { CGDisplayCopyDisplayMode($0)?.refreshRate }
        return DashboardState(
            language: L10n.preference, phase: c.phase, trial: c.trialState,
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            appearance: UserDefaults.standard.string(forKey: "UUWindowAppearance") ?? "system",
            sync: syncFile != nil, devices: sorted.map { DeviceEntry($0.element, styles: styles) },
            auto: !c.settings.paused, expand: c.settings.autoExpand, select: c.settings.autoSelect,
            multiple: c.settings.allowsMultiple, trusted: c.trusted, ready: c.protected, hotkey: c.hotkeyReady,
            original: c.original, matched: c.matched,
            activeName: c.activeName, currentName: c.display.current?.name, hz: currentHz,
            headline: c.headline, secondary: c.secondary, notice: c.notice, video: c.screenText,
            needsRetry: c.needsRetry, hasSession: c.display.hasSession,
            physical: PhysicalReport.screens(), canWrite: !ConfigStore.shared.loadFailure)
    }

    func endPreview() { coordinator.cancelTrial() }

    private func answer(_ message: String? = nil) -> DashboardReply {
        DashboardReply(state: snapshot(), message: message)
    }
    private func change(_ edit: (inout AppConfig) -> Void) throws {
        guard coordinator.change(edit) else { throw DashboardError(tr("error.save")) }
    }

    /// Keep presets stable after changing resolution without altering the connection identifier.
    private func remember(_ source: DeviceConfig, saved: DeviceConfig) {
        guard styles[saved.name] == nil, saved.hasSize else { return }
        guard saved.reference == nil else { return }
        let style = DisplayStyle(source.hasSize ? source : saved)
        guard style.valid else { return }
        styles[saved.name] = style
        do { try ConfigStore.write(styles, to: styleURL) } catch { Log.info("显示档位基准保存失败，分辨率已保留") }
    }

    private func save(_ req: DashboardRequest) throws -> DashboardReply {
        guard let name = req.name, let edit = req.edit else { throw DashboardError(tr("error.settings")) }
        let old = coordinator.settings.devices.first { $0.name == name }
        let manual = req.manual == true
        guard !manual || (old == nil && DeviceConfig.validName(name)) else {
            throw DashboardError(tr("fit.duplicate"))
        }
        let source = manual ? DeviceConfig.make(name: name, kind: edit.kind) : (old ?? candidates[name])
        guard let previous = source else { throw DashboardError(tr("error.refresh")) }
        guard old != nil || edit.on else { throw DashboardError(tr("error.enter")) }
        var next = try edit.applying(to: previous)
        if manual, let id = next.reference?.panel { next.platform = DisplayLibrary.bundled.panel(id)?.platform }
        if old != next {
            try change { settings in
                if let index = settings.devices.firstIndex(where: { $0.name == name }) {
                    settings.devices[index] = next
                } else {
                    settings.devices.append(next)
                }
            }
        }
        remember(previous, saved: next)
        candidates.removeValue(forKey: name)
        return answer(old == nil ? tr("result.added") : tr("result.saved"))
    }

    private func toggle(_ request: DashboardRequest) throws -> DashboardReply {
        guard let value = request.value, let key = request.key else { throw DashboardError(tr("error.toggle")) }
        switch key {
        case "auto": try change { $0.paused = !value }
        case "expand": try change { $0.autoExpand = value }
        case "select", "multiple":
            if value && (!coordinator.protected || coordinator.original || !coordinator.trusted) {
                throw DashboardError(tr("error.guard"))
            }
            if key == "multiple" {
                guard !value || coordinator.settings.autoSelect else {
                    throw DashboardError(tr("error.select"))
                }
                try change { $0.autoSelectMultiple = value }
            } else {
                try change { $0.autoSelect = value }
            }
        default: throw DashboardError(tr("error.option"))
        }
        return answer()
    }

    private func readDevices(_ reply: @escaping (Result<DashboardReply, Error>) -> Void) {
        guard coordinator.trusted, !readingDevices else {
            return reply(.failure(DashboardError(readingDevices ? tr("picker.reading") : tr("error.authorize"))))
        }
        readingDevices = true
        let active = coordinator.activeName
        io.async {
            let scanned = UUReader.readDevices() ?? []
            let mobile = scanned.filter { !$0.isComputerGroup && !$0.isSelf }
            DispatchQueue.main.async {
                self.readingDevices = false
                guard self.coordinator.trusted else { return reply(.failure(DashboardError(tr("error.revoked")))) }
                var choices = mobile
                if let active, !scanned.contains(where: { $0.name == active }) {
                    choices.append(UUDevice(name: active, isComputerGroup: false, isSelf: false))
                }
                self.candidates = [:]
                var found: [DeviceEntry] = []
                for item in choices {
                    let name = item.name
                    guard !name.isEmpty, name.count <= 255,
                        !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                        !self.coordinator.settings.devices.contains(where: { $0.name == name }),
                        self.candidates[name] == nil
                    else { continue }
                    var d = DeviceConfig.make(
                        name: name, kind: Presets.guessKind(name: name, isComputerGroup: false))
                    d.platform = item.platform
                    if let p = self.styles[name], p.valid {
                        d.width = p.sizes[1][0]
                        d.height = p.sizes[1][1]
                    }
                    self.candidates[name] = d
                    found.append(DeviceEntry(d, styles: self.styles))
                }
                let text = choices.isEmpty ? tr("picker.openUU") : tr("picker.complete")
                reply(.success(DashboardReply(rows: found, message: found.isEmpty ? text : nil)))
            }
        }
    }

    private func inspect(_ url: URL, exporting: Bool, reply: @escaping (Result<DashboardReply, Error>) -> Void) {
        let local = coordinator.settings.devices
        plan = nil
        io.async {
            let result = Result { try ProfileTransfer(url: url, exporting: exporting, local: local) }
            DispatchQueue.main.async {
                switch result {
                case .failure(let error): reply(.failure(error))
                case .success(let plan):
                    self.plan = plan
                    reply(
                        .success(
                            DashboardReply(
                                rows: plan.from.map { DeviceEntry($0, styles: self.styles) },
                                changed: plan.changed, token: plan.token)))
                }
            }
        }
    }

    private func confirm(_ token: String?, selected: [String]?, reply: @escaping (Result<DashboardReply, Error>) -> Void) {
        guard let plan, plan.token == token, !plan.changed.isEmpty, plan.local == coordinator.settings.devices
        else {
            return reply(.failure(DashboardError(tr("error.changed"))))
        }
        let merged: [DeviceConfig]
        do { merged = try plan.selecting(selected) }
        catch { return reply(.failure(error)) }
        self.plan = nil
        io.async {
            let result: Result<Void, Error> = Result {
                if plan.exporting {
                    try plan.export(backupIn: ConfigStore.dir)
                } else {
                    try plan.verify(plan.local)
                    try ProfileArchive.save(plan.local)
                }
            }
            DispatchQueue.main.async {
                do {
                    try result.get()
                    if !plan.exporting {
                        guard plan.local == self.coordinator.settings.devices else {
                            throw DashboardError(tr("error.changed"))
                        }
                        try self.change { $0.devices = merged }
                    }
                    let key = plan.exporting ? "result.updated" : "result.loaded"
                    reply(.success(self.answer(tr(key, String(selected?.count ?? plan.changed.count)))))
                } catch { reply(.failure(error)) }
            }
        }
    }

    private func portableFile(
        _ window: NSWindow, exporting: Bool, reply: @escaping (Result<DashboardReply, Error>) -> Void
    ) {
        if !exporting {
            let choose = NSOpenPanel()
            choose.allowedContentTypes = [.json]
            choose.directoryURL = UserDefaults.standard.url(forKey: "ScreenFitProfileDirectory")
            choose.canChooseDirectories = false
            choose.allowsMultipleSelection = false
            choose.title = tr("profile.import")
            choose.prompt = tr("editor.preview")
            choose.beginSheetModal(for: window) { response in
                guard response == .OK, let url = choose.url else {
                    return reply(.success(DashboardReply(cancelled: true)))
                }
                UserDefaults.standard.set(url.deletingLastPathComponent(), forKey: "ScreenFitProfileDirectory")
                self.inspect(url, exporting: false, reply: reply)
            }
            return
        }
        let rows = ProfileTransfer.portable(coordinator.settings.devices)
        guard !rows.isEmpty else { return reply(.failure(DashboardError(tr("error.none")))) }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.directoryURL = UserDefaults.standard.url(forKey: "ScreenFitProfileDirectory")
        panel.nameFieldStringValue = "ScreenFit-profiles.json"
        panel.title = tr("profile.export")
        panel.message = tr("profile.warn")
        panel.prompt = tr("action.export")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else {
                return reply(.success(DashboardReply(cancelled: true)))
            }
            self.io.async {
                let result: Result<DashboardReply, Error> = Result {
                    try ProfileArchive.checkDestination(url)
                    if let before = try ProfileTransfer.read(url) {
                        try ProfileArchive.save(ProfileTransfer.decode(before))
                    }
                    try ConfigStore.write(ProfileFile(format: 2, devices: rows), to: url)
                    UserDefaults.standard.set(url.deletingLastPathComponent(), forKey: "ScreenFitProfileDirectory")
                    return DashboardReply(message: tr("result.exported", String(rows.count)))
                }
                DispatchQueue.main.async { reply(result) }
            }
        }
    }

    // Selected files stay native. Script messages carry only the reviewed public values.
    private func communityFile(
        _ window: NSWindow, profile: CommunityProfile?, reply: @escaping (Result<DashboardReply, Error>) -> Void
    ) throws {
        if let profile {
            let checked = try profile.checked()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.title = tr("share.export")
            panel.message = tr("share.privacy")
            panel.nameFieldStringValue = "ScreenFit-\(checked.panel).json"
            panel.prompt = tr("action.export")
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else {
                    return reply(.success(DashboardReply(cancelled: true)))
                }
                self.io.async {
                    let result = Result { () -> DashboardReply in
                        try ProfileArchive.checkDestination(url)
                        if let data = try ProfileTransfer.read(url) { _ = try CommunityProfile.decode(data) }
                        try ConfigStore.write(checked, to: url)
                        return DashboardReply(message: tr("share.saved"))
                    }
                    DispatchQueue.main.async { reply(result) }
                }
            }
        } else {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.title = tr("share.import")
            panel.prompt = tr("editor.preview")
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else {
                    return reply(.success(DashboardReply(cancelled: true)))
                }
                self.io.async {
                    let result = Result { () -> DashboardReply in
                        guard let data = try ProfileTransfer.read(url) else { throw DashboardError(tr("share.invalid")) }
                        return DashboardReply(share: try CommunityProfile.decode(data))
                    }
                    DispatchQueue.main.async { reply(result) }
                }
            }
        }
    }

    private func history() -> DashboardReply {
        let attrs = try? FileManager.default.attributesOfItem(atPath: Log.url.path)
        let stamp =
            "\(L10n.code)-\(attrs?[.size] as? Int ?? 0)-\((attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        if stamp != lastHistoryStamp {
            lastHistoryStamp = stamp
            lastHistory = DashboardHistory.recent(from: Log.url)
        }
        return DashboardReply(events: lastHistory, stamp: stamp)
    }

    func perform(
        _ req: DashboardRequest, window: NSWindow, reply: @escaping (Result<DashboardReply, Error>) -> Void
    ) {
        do {
            switch req.op {
            case "state":
                var result = answer()
                if req.key != L10n.code { result.strings = L10n.interface }
                reply(.success(result))
            case "language":
                guard let code = req.key, L10n.select(code) else { throw DashboardError(tr("error.language")) }
                SettingsWindow.installMenus()
                var result = answer()
                result.strings = L10n.interface
                reply(.success(result))
            case "prepare":
                guard let name = req.name, DeviceConfig.validName(name),
                    !coordinator.settings.devices.contains(where: { $0.name == name })
                else { throw DashboardError(tr("fit.duplicate")) }
                let kind = Presets.guessKind(name: name, isComputerGroup: false)
                let candidate = DeviceConfig.make(name: name, kind: kind)
                reply(.success(DashboardReply(rows: [DeviceEntry(candidate, styles: [:])])))
            case "library": reply(.success(DashboardReply(library: DisplayLibrary.bundled)))
            case "shareImport": try communityFile(window, profile: nil, reply: reply)
            case "shareExport":
                guard let profile = req.share else { throw DashboardError(tr("share.invalid")) }
                try communityFile(window, profile: profile, reply: reply)
            case "archives":
                io.async {
                    let entries = ProfileArchive.list()
                    DispatchQueue.main.async { reply(.success(DashboardReply(archives: entries))) }
                }
            case "archive":
                guard let id = req.key, ProfileArchive.list().contains(where: { $0.id == id }) else {
                    throw DashboardError(tr("error.changed"))
                }
                inspect(ProfileArchive.folder.appendingPathComponent(id), exporting: false, reply: reply)
            case "history": reply(.success(history()))
            case "appearance":
                guard let theme = req.key, ["light", "dark", "system"].contains(theme) else {
                    throw DashboardError(tr("error.option"))
                }
                UserDefaults.standard.set(theme, forKey: "UUWindowAppearance")
                SettingsWindow.updateAppearance(window)
                reply(.success(answer()))
            case "toggle": reply(.success(try toggle(req)))
            case "tryDisplay":
                guard let name = req.name, let edit = req.edit,
                    let source = coordinator.settings.devices.first(where: { $0.name == name }),
                    coordinator.beginTrial(try edit.applying(to: source))
                else { throw DashboardError(tr("trial.blocked")) }
                reply(.success(answer()))
            case "keepDisplay":
                guard let id = req.token, coordinator.keepTrial(id) else {
                    throw DashboardError(tr("trial.blocked"))
                }
                reply(.success(answer(tr("result.saved"))))
            case "cancelDisplay":
                if req.token == coordinator.trialState?.id { endPreview() }
                reply(.success(answer(tr("trial.cancelled"))))
            case "save": reply(.success(try save(req)))
            case "readDevices": readDevices(reply)
            case "requestAccess":
                if !coordinator.trusted { requestAccess() }
                reply(.success(answer()))
            case "retry":
                guard !coordinator.original, !coordinator.settings.paused, coordinator.trusted else {
                    throw DashboardError(tr("error.enable"))
                }
                coordinator.retry()
                reply(.success(answer(tr("result.retry"))))
            case "restore":
                guard !coordinator.original else { throw DashboardError(tr("error.other")) }
                coordinator.restorePhysical()
                reply(.success(answer(tr("result.restore"))))
            case "syncSummary":
                guard let syncFile else { throw DashboardError(tr("nav.profilesHelp")) }
                io.async {
                    let result = Result { try ProfileTransfer.decode(ProfileTransfer.read(syncFile)) }
                    DispatchQueue.main.async {
                        reply(
                            result.map { rows in
                                DashboardReply(rows: rows.map { DeviceEntry($0, styles: self.styles) })
                            })
                    }
                }
            case "transfer":
                guard let exporting = req.value else { throw DashboardError(tr("error.request")) }
                if let syncFile {
                    inspect(syncFile, exporting: exporting, reply: reply)
                } else {
                    portableFile(window, exporting: exporting, reply: reply)
                }
            case "confirm": confirm(req.token, selected: req.selected, reply: reply)
            default: throw DashboardError(tr("error.request"))
            }
        } catch { reply(.failure(error)) }
    }
}
