import AppKit
import SwiftUI

/// Owns the one settings window. The app is an accessory app, so this only shows and focuses the window;
/// it never touches the activation policy.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let preferences: Preferences
    private var window: SettingsWindow?
    private var needsCentering = true

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init()
    }

    func show() {
        let window = self.window ?? makeWindow()
        if needsCentering {
            window.center()
            needsCentering = false
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> SettingsWindow {
        let width: CGFloat = 460
        let maxHeight: CGFloat = 640

        let hosting = NSHostingController(rootView: SettingsView(preferences: preferences))
        hosting.sizingOptions = []
        let fitted = hosting.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = min(max(fitted.height, 320), maxHeight)

        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L("settings.title")
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: width, height: height))
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        self.window = window
        return window
    }

    /// An accessory app stays active after its last window closes; hiding gives the keyboard back to the app before.
    func windowWillClose(_ notification: Notification) {
        NSApp.hide(nil)
    }
}

/// NSWindow normally closes on Cmd-W through a menu item; this app has no menu of its own.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // The shortcut recorder gets the first look, so Cmd-W can be recorded as a shortcut.
        if super.performKeyEquivalent(with: event) { return true }
        if event.type == .keyDown,
           event.modifierFlags.intersection([.control, .option, .shift, .command]) == .command,
           event.characters(byApplyingModifiers: .command)?.lowercased() == "w" {
            close()
            return true
        }
        return false
    }
}
