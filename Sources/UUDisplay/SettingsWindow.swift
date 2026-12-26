import AppKit
import WebKit

/// Only the bundled main document can talk to the typed settings service.
@MainActor
final class DashboardHost: NSObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
    let web: WKWebView
    let page: URL
    private let service: DashboardServing
    private var failedLoads = 0
    private var disposed = false
    private weak var host: NSWindow?
    private static let channel = "uu"

    init(frame: NSRect, page: URL, service: DashboardServing) {
        self.page = page.standardizedFileURL
        self.service = service
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController = WKUserContentController()
        if let data = try? JSONEncoder().encode(L10n.interface) {
            let initial = "window.screenFitLocale = " + String(decoding: data, as: UTF8.self) + ";"
            config.userContentController.addUserScript(
                WKUserScript(source: initial, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        web = WKWebView(frame: frame, configuration: config)
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.allowsMagnification = false
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: Self.channel)
    }
    func start(in window: NSWindow) {
        host = window
        web.autoresizingMask = [.width, .height]
        window.contentView = web
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }
    func dispose() {
        service.endPreview()
        disposed = true
        web.configuration.userContentController.removeScriptMessageHandler(forName: Self.channel, contentWorld: .page)
        web.navigationDelegate = nil
        web.stopLoading()
        host = nil
    }

    private func matches(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return url.standardizedFileURL.path == page.path && url.query == nil
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let safe = !disposed && webView === web && action.targetFrame?.isMainFrame == true && matches(action.request.url)
        decisionHandler(safe ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard !disposed, message.webView === web, message.name == Self.channel,
            message.frameInfo.isMainFrame, matches(message.frameInfo.request.url), matches(web.url),
            let window = host, let text = message.body as? String, text.utf8.count <= 1_048_576,
            let req = try? JSONDecoder().decode(DashboardRequest.self, from: Data(text.utf8))
        else { return replyHandler(nil, tr("error.host")) }
        service.perform(req, window: window) { result in
            do {
                let payload = try result.get()
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                replyHandler(String(decoding: try encoder.encode(payload), as: UTF8.self), nil)
            } catch {
                replyHandler(nil, (error as? DashboardError)?.errorDescription ?? tr("error.access"))
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard !disposed else { return }
        service.endPreview()
        if failedLoads < 2 {
            failedLoads += 1
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else { showFailure() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showFailure() }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { showFailure() }
    private func showFailure() {
        guard !disposed, let host, host.attachedSheet == nil else { return }
        service.endPreview()
        let alert = NSAlert()
        alert.messageText = tr("error.load")
        alert.informativeText = tr("error.loadHelp")
        alert.beginSheetModal(for: host)
    }
}

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var dashboard: DashboardHost?
    private var service: DashboardService?
    static let appearanceKey = "UUWindowAppearance"

    static func installMenus() {
        let menu = NSMenu()
        let main = menu.addItem(withTitle: "ScreenFit", action: nil, keyEquivalent: "")
        let application = NSMenu(title: "ScreenFit")
        application.addItem(withTitle: tr("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.submenu = application
        let edit = menu.addItem(withTitle: tr("common.edit"), action: nil, keyEquivalent: "")
        let actions = NSMenu(title: tr("common.edit"))
        for (label, selector, key) in [(tr("menu.undo"),"undo:","z"), (tr("menu.redo"),"redo:","Z"), (tr("menu.cut"),"cut:","x"),
                                        (tr("menu.copy"),"copy:","c"), (tr("menu.paste"),"paste:","v"), (tr("menu.all"),"selectAll:","a")] {
            actions.addItem(withTitle: label, action: Selector(selector), keyEquivalent: key)
        }
        edit.submenu = actions
        let windows = menu.addItem(withTitle: tr("menu.window"), action: nil, keyEquivalent: "")
        let items = NSMenu(title: tr("menu.window"))
        items.addItem(withTitle: tr("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        items.addItem(withTitle: tr("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.submenu = items
        NSApp.mainMenu = menu
    }

    static func updateAppearance(_ window: NSWindow) {
        switch UserDefaults.standard.string(forKey: appearanceKey) {
        case "dark": window.appearance = NSAppearance(named: .darkAqua)
        case "light": window.appearance = NSAppearance(named: .aqua)
        default: window.appearance = nil
        }
    }

    func show(_ model: Coordinator) {
        if let w = window {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        Self.installMenus()
        guard let page = Bundle.main.resourceURL?.appendingPathComponent("UI/index.html"),
            FileManager.default.fileExists(atPath: page.path) else {
            let alert = NSAlert()
            alert.messageText = tr("error.missing")
            alert.informativeText = tr("error.bundle")
            alert.runModal()
            return
        }
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = NSRect(x: 0, y: 0, width: min(1240, max(320, visible.width - 40)),
            height: min(805, max(420, visible.height - 65)))
        let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        w.title = "ScreenFit"
        w.contentMinSize = NSSize(width: min(760,frame.width), height: min(540,frame.height))
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        if w.setFrameAutosaveName("UUAdaptiveDashboard") { _ = w.setFrameUsingName("UUAdaptiveDashboard") }
        w.setFrame(w.constrainFrameRect(w.frame, to: NSScreen.main), display: false)
        Self.updateAppearance(w)
        let api = service ?? DashboardService(model)
        service = api
        let host = DashboardHost(frame: frame, page: page, service: api)
        dashboard = host
        window = w
        host.start(in: w)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        dashboard?.dispose()
        dashboard = nil
        window = nil
    }
}
