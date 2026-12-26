import AppKit
import Combine
import CoreGraphics
import Foundation

final class Coordinator: ObservableObject {
    let display = DisplayManager()
    private let capture = CaptureReader()
    private let monitor = UUMonitor()
    private let watchdog = Watchdog()
    private var connection = UUConnectionState()
    private var timer: Timer?
    private var intent: DeviceConfig?
    private var selectionBegan: Double?
    private var verificationBegan: Double?
    private var signal: Presence = .unavailable
    private var lastBeat = -Double.infinity
    private var lastRead = -Double.infinity
    private var settleUntil = 0.0
    private var idleSince: Double?
    private var holding = false
    private var stopping = false
    private var gated = true
    private var lastCapture: CGDirectDisplayID?
    private var lastConnectedCapture: CGDirectDisplayID?
    private var hadOriginal = false
    private var sourceSince: Double?
    private var stableSource: CGDirectDisplayID?
    private var localGuard = false
    var registerHotkey: (() -> Bool)?
    private(set) var hotkeyReady = false
    @Published private(set) var settings = ConfigStore.shared.config
    @Published private var titleText: SessionText = "session.preparing"
    @Published private var detailText: SessionText = "session.check"
    var phase: String { titleText.key }
    var headline: String { titleText.text }
    var secondary: String { detailText.text }
    @Published private(set) var trusted = false
    @Published private(set) var protected = false
    @Published private(set) var original = false
    @Published private(set) var matched = false
    @Published private(set) var activeName: String?
    @Published private var videoText: SessionText = "session.noVideo"
    var screenText: String { videoText.text }
    @Published private(set) var needsRetry = false
    @Published private var reasonText: SessionText?
    var notice: String { reasonText?.text ?? "" }

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var originalRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.corndog.uudisplay")
            .contains(where: { !$0.isTerminated })
    }

    func start() {
        if PhysicalDisplays.hasPending { hold("event.abrupt") }
        display.recoverIfNeeded()
        display.captureSource = { [capture] in capture.current.singleDisplay }
        display.shouldDisablePhysical = { [weak self] in self?.canSelect() ?? false }
        display.onSelect = { [weak self] _ in
            guard let self else { return }
            self.selectionBegan = self.now
            self.verificationBegan = self.now
        }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.07
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    // Trial state is intentionally absent from AppConfig. A crash cannot make a trial permanent.
    private struct Trial {
        let id = UUID().uuidString
        let previous: DeviceConfig
        let target: DeviceConfig
        let until: TimeInterval
    }
    private var trial: Trial?

    private func confirmed(_ device: DeviceConfig) -> Bool {
        guard !stopping, !gated, !holding, !original, !settings.paused, trusted, protected,
            watchdog.ready, capture.ready, !display.topologyChanged, !display.blocked,
            signal == .identified(device.name), now - lastRead < 2.0, activeName == device.name,
            let id = display.screenID, device.sameScreen(as: display.current),
            capture.current.singleDisplay == id, PhysicalDisplays.active(id),
            let mode = CGDisplayCopyDisplayMode(id) else { return false }
        return device.isExactMode(mode)
    }

    var trialState: TrialState? {
        guard let trial else { return nil }
        let remaining = max(0, Int(ceil(trial.until - now)))
        return TrialState(id: trial.id, remaining: remaining, ready: remaining > 0 && confirmed(trial.target))
    }

    func beginTrial(_ device: DeviceConfig) -> Bool {
        guard trial == nil, let old = settings.devices.first(where: { $0.name == device.name }),
            old.kind != .computer, device.kind != .computer, device.validOptions, device.hasSize,
            !old.sameScreen(as: device), matched, confirmed(old) else { return false }
        trial = Trial(previous: old, target: device, until: now + 20)
        matched = false
        setIntent(device)
        return trial != nil
    }

    func cancelTrial() {
        guard let previous = trial?.previous else { return }
        trial = nil
        matched = false
        if !stopping, !holding, !gated, activeName == previous.name,
            settings.devices.contains(previous), signal == .identified(previous.name) {
            setIntent(previous)
        } else {
            setIntent(nil)
        }
    }

    func keepTrial(_ id: String) -> Bool {
        guard let active = trial, active.id == id, now < active.until, confirmed(active.target),
            let i = settings.devices.firstIndex(of: active.previous) else { return false }
        trial = nil
        if change({ $0.devices[i] = active.target }) { return true }
        // A failed file write is not approval to continue running the new mode.
        trial = active
        cancelTrial()
        return false
    }


    private func canSelect() -> Bool {
        guard !stopping, !gated, !holding, settings.autoSelect, !settings.paused,
            trusted, protected, watchdog.ready, capture.ready, !originalRunning,
            let target = intent, target.sameScreen(as: display.current), connection.name == target.name
        else { return false }
        guard let layout = display.originals, layout.canSuspend,
            layout.screens.count == 1 || settings.allowsMultiple
        else { return false }
        if display.physicalOff { return true }
        // A trial can use an existing handover but must not disconnect additional monitors.
        guard trial == nil else { return false }
        guard signal == .identified(target.name), now - lastRead < 2.0,
            let since = sourceSince, now - since >= 0.45,
            let video = capture.current.singleDisplay, video == stableSource, layout.ids.contains(video),
            PhysicalDisplays.active(video)
        else { return false }
        return true
    }

    private func tick() {
        let time = now
        if time - lastBeat >= 0.9 {
            lastBeat = time
            watchdog.tick()
            if !stopping {
                capture.ensureRunning()
                let orig = originalRunning
                if orig != original { original = orig }
                if !orig && !hotkeyReady { hotkeyReady = registerHotkey?() ?? false }
                let ax = UUReader.isTrusted
                if ax != trusted {
                    trusted = ax
                    Log.info(ax ? "设备控制权限可用" : "等待设备控制权限")
                }
            }
        }
        guard !stopping else { return }
        let protection = watchdog.ready && PhysicalDisplays.available
        if protection != localGuard {
            localGuard = protection
            Log.info(protection ? "独立恢复保护就绪" : "恢复保护不可用")
        }
        let canRecover = protection && hotkeyReady
        if canRecover != protected { protected = canRecover }
        let video = capture.current.display
        if lastCapture != video {
            lastCapture = video
            videoText = video.map { SessionText("session.video", String($0)) } ?? "session.noVideo"
            Log.info(videoText.log)
        }
        let source = capture.current.singleDisplay
        if stableSource != source {
            stableSource = source
            sourceSince = source == nil ? nil : time
        }

        if original {
            hadOriginal = true
            settleUntil = time + 3.0
        }
        let prevent =
            original || !trusted || settings.paused || time < settleUntil || ConfigStore.shared.loadFailure
        if prevent {
            trial = nil
            if !gated {
                monitor.reset()
                connection.clear()
                signal = .unavailable
                setIntent(nil)
                gated = true
            }
            if ConfigStore.shared.loadFailure { return status("session.config", "session.pausedConfig") }
            if !trusted { return status("session.grant", "session.grantHelp") }
            if original { return status("session.original", "session.waitOriginal") }
            if settings.paused { return status("session.paused", "session.resume") }
            return status("session.settle", "session.takeover")
        }
        if gated {
            if hadOriginal && DisplayManager.onlineDisplays().contains(where: DisplayManager.isVirtual) {
                return status("session.previous", "session.unchanged")
            }
            hadOriginal = false
            gated = false
            monitor.reset()
            lastRead = time
        }

        if let pending = trial, time >= pending.until || !canRecover || !capture.ready {
            cancelTrial()
        }
        if !holding, intent != nil, display.topologyChanged {
            hold("event.layout")
        }
        if display.physicalOff && (!canRecover || !capture.ready) && !holding {
            hold("event.lost")
        }
        if time - lastRead > 15 && intent != nil && !holding {
            hold("event.timeout")
        }
        monitor.poll(now: time, expand: settings.autoExpand && !holding, video: video != nil) {
            [weak self] result in
            guard let self, !self.stopping, !self.gated else { return }
            self.read(result)
        }
        if display.waitingForDesktop {
            return status("session.missing", "session.reconnect")
        }
        if holding { return status("session.hold", reasonText ?? "session.reset") }
        if display.blocked && intent != nil {
            hold("event.failed")
            return
        }
        display.check()
        guard let target = intent else {
            if display.hasSession { return status("session.restoring", "session.checkBefore") }
            switch signal {
            case .collapsed: status("session.collapsed", settings.autoExpand ? "session.expand" : "session.expandHelp")
            case .ambiguous: status("session.ambiguous", "session.waitOne")
            case .waiting: status("session.reading", "session.waitName")
            case .identified(let name):
                if connection.name == name,
                    !settings.devices.contains(where: { $0.name == name && $0.kind != .computer && $0.hasSize })
                {
                    status("session.unknown", "session.add")
                } else {
                    status("session.confirm", "session.resolution")
                }
            case .idle: status("session.idle", "session.idleHelp")
            case .unavailable: status(video == nil ? "session.uu" : "session.ui", "session.uuHelp")
            }
            return
        }
        guard let screen = display.screenID, target.sameScreen(as: display.current) else {
            return status(SessionText("session.target", target.name), SessionText("session.size", String(target.width), String(target.height), target.hiDPI ? " HiDPI" : ""))
        }
        let correct =
            capture.current.singleDisplay == screen && PhysicalDisplays.active(screen)
            && CGDisplayCopyDisplayMode(screen).map(target.isExactMode) == true
        if correct {
            verificationBegan = nil
            if lastConnectedCapture != screen {
                Log.info("已核实 UU 正在传输 #\(screen) · \(target.sizeLabel)")
                lastConnectedCapture = screen
            }
            selectionBegan = nil
            let scale = target.hiDPI ? 2 : 1
            let resolution = "\(target.width/scale) × \(target.height/scale)" + (target.hiDPI ? " HiDPI" : "")
            status(SessionText("session.fitted", target.name), SessionText("session.mode", resolution, "\(target.width) × \(target.height)"), ok: true)
        } else if display.physicalOff || selectionBegan != nil {
            if verificationBegan == nil { verificationBegan = time }
            if time - (verificationBegan ?? time) > 11 {
                hold("event.video")
            } else {
                status(SessionText("session.switch", target.name), SessionText("session.confirmScreen", String(screen)))
            }
        } else if display.preparing {
            status(SessionText("session.target", target.name), SessionText("session.size", String(target.width), String(target.height), target.hiDPI ? " HiDPI" : ""))
        } else {
            let multiple = (display.originals?.screens.count ?? 0) > 1 && !settings.allowsMultiple
            let manual =
                !settings.autoSelect || !protected || !capture.ready || multiple
                || display.originals?.canSuspend != true
                || stableSource.map { display.originals?.ids.contains($0) } != true
            let hint: SessionText =
                multiple && settings.autoSelect
                ? "session.selectManual" : SessionText("session.choose", target.name)
            status(
                manual ? SessionText("session.created", target.name) : "session.checkSelect",
                manual ? hint : "session.verify")
        }
    }

    private func read(_ result: Presence) {
        let time = now
        lastRead = time
        let video = capture.current.display != nil
        if signal != result {
            switch result {
            case .identified(let s):
                Log.info(settings.devices.contains(where: { $0.name == s }) ? "被控详情已匹配 \(s)" : "被控详情为未配置的设备")
            case .collapsed: Log.info("被控详情收起")
            case .idle, .unavailable: Log.info("当前未读到本机被控详情")
            case .ambiguous: Log.info("多台设备正在控制")
            case .waiting: Log.info("设备列表更新中")
            }
        }
        signal = result
        connection.update(result, video: video, now: time)
        if result.connected {
            idleSince = nil
        } else {
            if idleSince == nil { idleSince = time }
            if holding && !video && time - (idleSince ?? time) >= 7 {
                holding = false
                needsRetry = false
                reasonText = nil
            }
        }
        if activeName != connection.name { activeName = connection.name }
        guard !holding else { return }
        if let pending = trial {
            if activeName == pending.target.name && result == .identified(pending.target.name) { return }
            // A replacement name needs two positive reads. Preserve the existing screen until
            // the normal handover can replace it, instead of briefly re-enabling physical outputs.
            if case .identified = result {
                trial = nil
            } else {
                cancelTrial()
            }
        }
        guard let name = connection.name,
            let candidate = settings.devices.first(where: {
                $0.name == name && $0.kind != .computer && $0.hasSize
            })
        else {
            setIntent(nil)
            return
        }
        if candidate.sameScreen(as: intent) { return }
        guard result == .identified(name) else { return }
        if intent == nil && !display.idle { return }
        setIntent(candidate)
    }

    private func setIntent(_ device: DeviceConfig?) {
        guard intent != device else { return }
        intent = device
        selectionBegan = nil
        verificationBegan = nil
        lastConnectedCapture = nil
        if let device {
            guard display.create(device) else {
                hold("event.unknown")
                return
            }
        } else {
            display.remove()
        }
    }
    private func status(_ title: SessionText, _ detail: SessionText, ok: Bool = false) {
        if titleText != title { titleText = title }
        if detailText != detail { detailText = detail }
        if matched != ok { matched = ok }
    }
    private func hold(_ reason: SessionText) {
        trial = nil
        holding = true
        reasonText = reason
        needsRetry = true
        Log.info(reason.log)
        setIntent(nil)
    }
    func restorePhysical() {
        guard !stopping else { return }
        hold("event.manual")
        monitor.reset()
    }
    func retry() {
        guard !stopping else { return }
        cancelTrial()
        holding = false
        reasonText = nil
        needsRetry = false
        if intent == nil { connection.clear() }
        monitor.reset()
        lastRead = now
        signal = .unavailable
        if intent != nil {
            // 原屏仍有人使用时，重新识别不应重建同规格的屏幕。
            display.retrySelection()
        }
    }
    @discardableResult
    func change(_ update: (inout AppConfig) -> Void) -> Bool {
        cancelTrial()
        var next = settings
        update(&next)
        do {
            try ConfigStore.shared.save(next)
            let before = settings
            settings = next
            let multiple = (display.originals?.screens.count ?? 0) > 1
            if (!next.autoSelect && before.autoSelect)
                || (multiple && !next.allowsMultiple && before.allowsMultiple)
            {
                selectionBegan = nil
                verificationBegan = nil
                display.restorePhysicalNow(override: false)
            } else if next.autoSelect
                && (!before.autoSelect || multiple && next.allowsMultiple && !before.allowsMultiple)
            {
                display.retrySelection()
            }
            if !next.paused && before.paused { retry() }
            if !holding { reasonText = nil }
            tick()
            return true
        } catch {
            reasonText = "event.write"
            return false
        }
    }
    func shutdown(completion: @escaping () -> Void) {
        stopping = true
        trial = nil
        monitor.reset()
        capture.stop()
        display.remove { [weak self] in
            self?.timer?.invalidate()
            self?.watchdog.stop()
            DispatchQueue.main.async { completion() }
        }
    }
}
