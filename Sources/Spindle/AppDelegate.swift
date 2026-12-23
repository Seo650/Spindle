import AppKit
import SpindleCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let env: AppEnvironment
    private(set) var preferences: Preferences!
    private(set) var model: CaptureModel!
    private(set) var panel: PanelController!
    private(set) var status: StatusItemController!
    private(set) var settings: SettingsWindowController!
    var afterLaunch: (AppDelegate) -> Void = { _ in }

    init(env: AppEnvironment) {
        self.env = env
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.editMenu()
        let hotkeys = HotkeyCenter()
        preferences = Preferences(env: env, hotkeys: hotkeys)
        model = CaptureModel(preferences: preferences)
        panel = PanelController(model: model)
        status = StatusItemController()
        settings = SettingsWindowController(preferences: preferences)

        panel.iconFrame = { [weak self] in self?.status.visibleFrame }
        model.didSave = { [weak self] in self?.status.flashSaved() }
        model.openSettings = { [weak self] in self?.showSettings() }
        status.onSettings = { [weak self] in self?.showSettings() }
        status.onClick = { [weak self] in self?.iconClicked() }
        hotkeys.onPress = { [weak self] in self?.panel.toggle() }
        preferences.activateHotkey()
        preferences.enableLoginItemOnFirstLaunch()

        // With no Dock icon and no window, a first launch would otherwise look like nothing happened.
        if preferences.folders.defaultFolder == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.panel.show() }
        }
        afterLaunch(self)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        panel.close()
        model.saveDraft()
    }

    private func showSettings() {
        panel.close()
        settings.show()
    }

    private func iconClicked() {
        // Pressing the icon first takes the focus away, which closes the popup; do not open it right again.
        if !panel.isOpen, ProcessInfo.processInfo.systemUptime - panel.closedByFocusLossAt < 0.3 { return }
        panel.toggle()
    }

    /// Never visible for an accessory app, but text fields in the settings window get their shortcuts from it.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.addItem(item)
        return main
    }
}
