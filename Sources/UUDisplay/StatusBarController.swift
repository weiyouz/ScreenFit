import AppKit
import Combine

final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: Coordinator
    private let openSettings: () -> Void
    private var changes: AnyCancellable?
    private var languageChange: AnyCancellable?

    init(_ model: Coordinator, open: @escaping () -> Void) {
        self.model = model
        self.openSettings = open
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        changes = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }
        languageChange = NotificationCenter.default.publisher(for: L10n.didChange).sink { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }
    private func refresh() {
        let image = NSImage(
            systemSymbolName: model.matched ? "rectangle.stack.fill" : "rectangle.on.rectangle",
            accessibilityDescription: "ScreenFit")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.appearsDisabled = model.settings.paused
        item.button?.toolTip = "ScreenFit · \(model.headline)"
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for line in [model.headline, model.secondary] {
            let row = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            row.isEnabled = false
            menu.addItem(row)
        }
        menu.addItem(.separator())
        menu.addItem(action(tr("menu.devices"), #selector(settings), key: ","))
        let enabled = action(tr("nav.auto"), #selector(toggle))
        enabled.state = model.settings.paused ? .off : .on
        menu.addItem(enabled)
        let select = action(tr("auto.select"), #selector(selection))
        select.state = model.settings.autoSelect ? .on : .off
        select.isEnabled = model.settings.autoSelect || (model.protected && model.trusted && !model.original)
        menu.addItem(select)
        let detect = action(tr("action.retry"), #selector(retry))
        detect.isEnabled = model.trusted && !model.original && !model.settings.paused
        menu.addItem(detect)
        let safe = action(tr("action.restore") + "    ⌃⌥⌘9", #selector(restore))
        safe.isEnabled = !model.original
        menu.addItem(safe)
        menu.addItem(.separator())
        menu.addItem(action(tr("menu.quit"), #selector(quit), key: "q"))
    }
    private func action(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        item.target = self
        return item
    }
    @objc private func settings() { openSettings() }
    @objc private func restore() { model.restorePhysical() }
    @objc private func retry() { model.retry() }
    @objc private func toggle() { model.change { $0.paused.toggle() } }
    @objc private func selection() { model.change { $0.autoSelect.toggle() } }
    @objc private func quit() { NSApp.terminate(nil) }
}
