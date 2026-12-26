import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Darwin
import Foundation

private let recoveryRequest = Notification.Name("local.uuadaptive.distribution.restore")
private let showOptions = Notification.Name("local.uuadaptive.distribution.settings")

signal(SIGPIPE, SIG_IGN)
let args = CommandLine.arguments
if args.count == 3, args[1] == "--protect", let parent = pid_t(args[2]) { Watchdog.run(parent: parent) }

// 只列出屏幕类型和显示模式，不输出硬件标识，不启动监控，不更改桌面。
if args.dropFirst().first == "--displays" {
    let ids = DisplayManager.onlineDisplays()
    let panels = ids.compactMap(DisplayHardware.snapshot)
    let layout = NativeLayout(nonce: "inspection", screens: panels)
    for screen in panels {
        let kind = screen.kind == .builtIn ? tr("local.builtin") : (screen.kind == .external ? tr("local.external") : tr("local.other"))
        let m = screen.mode
        let role = PhysicalDisplays.active(screen.id) ? (screen.isPrimary ? tr("local.primary") : tr("cli.extended")) : tr("cli.inactive")
        print(screen.label, kind, role, "\(m.pixelsX)×\(m.pixelsY)", "\(tr("device.desktop")) \(m.width)×\(m.height)", "\(m.hz) Hz")
    }
    let ok =
        ids.count == panels.count && layout.canSuspend && ids.allSatisfy(PhysicalDisplays.active)
        && PhysicalDisplays.available && !PhysicalDisplays.hasPending
    print(tr("cli.layout"), ok ? tr("cli.valid") : tr("cli.check"), tr("cli.recovery"), PhysicalDisplays.hasPending ? tr("cli.yes") : tr("cli.no"))
    exit(ok ? 0 : 1)
}

if args.dropFirst().first == "--recover" {
    DistributedNotificationCenter.default().postNotificationName(
        recoveryRequest, object: nil, userInfo: nil, deliverImmediately: true)
    for _ in 0..<30 {
        if !PhysicalDisplays.hasPending { break }
        Thread.sleep(forTimeInterval: 0.2)
    }
    if PhysicalDisplays.hasPending { _ = PhysicalDisplays.restore(reason: "手动恢复") }
    let online = DisplayManager.onlineDisplays()
    let active =
        !PhysicalDisplays.hasPending
        && online.contains(where: {
            PhysicalDisplays.active($0) && DisplayHardware.snapshot($0).map { $0.kind != .other } == true
        })
    if active && PhysicalDisplays.hasSession
        && online.allSatisfy({ !DisplayManager.isVirtual($0) })
        && NSRunningApplication.runningApplications(withBundleIdentifier: "local.uuadaptive.distribution")
            .allSatisfy({ $0.processIdentifier == getpid() })
    {
        _ = PhysicalDisplays.restoreLayout()
    }
    print(active ? tr("local.online") : tr("cli.missing"))
    exit(active ? 0 : 1)
}
if args.dropFirst().first == "--diagnose" {
    if PhysicalDisplays.hasPending
        || NSRunningApplication.runningApplications(withBundleIdentifier: "local.uuadaptive.distribution").contains(where: {
            $0.processIdentifier != getpid()
        })
    {
        print(tr("cli.skip"))
        exit(2)
    }
    let watchdog = Watchdog()
    let streams = CaptureReader()
    watchdog.tick()
    streams.ensureRunning()
    let until = Date().addingTimeInterval(5)
    while (!watchdog.ready || !streams.ready) && Date() < until {
        watchdog.tick()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    print(
        tr("cli.count"), ConfigStore.mobile(at: ConfigStore.original).count, tr("cli.guard"), watchdog.ready,
        tr("cli.support"), PhysicalDisplays.available, tr("cli.video"), streams.current.display ?? 0)
    print(tr("cli.displays"), DisplayManager.onlineDisplays(), tr("cli.pending"), PhysicalDisplays.hasPending)
    streams.stop()
    watchdog.stop()
    exit(0)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = Coordinator()
    private let options = SettingsWindow()
    private var status: StatusBarController?
    private var hotkey: EventHotKeyRef?
    private var cleanup = false
    private var finished = false
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("启动 ScreenFit")
        activity = ProcessInfo.processInfo.beginActivity(
            options: [
                .automaticTerminationDisabled, .suddenTerminationDisabled, .userInitiatedAllowingIdleSystemSleep,
            ], reason: "守护远程连接和恢复显示器")
        let notifications = DistributedNotificationCenter.default()
        notifications.addObserver(self, selector: #selector(restore(_:)), name: recoveryRequest, object: nil)
        notifications.addObserver(self, selector: #selector(show(_:)), name: showOptions, object: nil)
        status = StatusBarController(coordinator) { [weak self] in self?.openOptions() }
        installKeyHandler()
        coordinator.registerHotkey = { [weak self] in self?.register() ?? false }
        coordinator.start()
        if !UUReader.isTrusted || args.contains("--settings") || coordinator.settings.devices.isEmpty {
            openOptions()
        }
        if args.contains("--request-access") { requestAccess() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openOptions()
        return true
    }
    private func openOptions() { options.show(coordinator) }
    @objc private func restore(_ n: Notification) {
        DispatchQueue.main.async { self.coordinator.restorePhysical() }
    }
    @objc private func show(_ n: Notification) { DispatchQueue.main.async { self.openOptions() } }
    private func installKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, ctx in
                guard let ctx else { return noErr }
                let delegate = Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue()
                DispatchQueue.main.async { delegate.coordinator.restorePhysical() }
                return noErr
            }, 1, &spec, me, nil)
        keyHandlerReady = installed == noErr
    }
    private var keyHandlerReady = false
    private func register() -> Bool {
        guard keyHandlerReady else { return false }
        if hotkey != nil { return true }
        let id = EventHotKeyID(signature: OSType(0x5541_4450), id: 9)
        let err = RegisterEventHotKey(
            UInt32(kVK_ANSI_9), UInt32(cmdKey | optionKey | controlKey), id,
            GetApplicationEventTarget(), 0, &hotkey)
        if err == noErr { Log.info("已注册 ⌃⌥⌘9 恢复快捷键") }
        return err == noErr
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if finished { return .terminateNow }
        if cleanup { return .terminateCancel }
        cleanup = true
        coordinator.shutdown {
            self.finished = true
            Log.info("已完成清理，退出伴侣")
            NSApp.terminate(nil)
        }
        return .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        DistributedNotificationCenter.default().removeObserver(self)
    }
}

let directory = ConfigStore.dir
try FileManager.default.createDirectory(
    at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let instanceFD = open(directory.appendingPathComponent("run.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
guard instanceFD >= 0 else { exit(1) }
if flock(instanceFD, LOCK_EX | LOCK_NB) != 0 {
    DistributedNotificationCenter.default().postNotificationName(
        showOptions, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
