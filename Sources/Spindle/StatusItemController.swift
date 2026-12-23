import AppKit

@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pin = StatusItemController.pinImage()
    private var flashTimer: Timer?

    var onClick: () -> Void = {}
    var onSettings: () -> Void = {}

    override init() {
        super.init()
        item.autosaveName = "Spindle"
        guard let button = item.button else { return }
        button.image = pin
        button.toolTip = "Spindle"
        button.setAccessibilityLabel("Spindle")
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// nil when the icon is behind the notch, pushed off the menu bar, or the menu bar is hidden.
    var visibleFrame: NSRect? {
        guard let window = item.button?.window, window.isVisible, window.occlusionState.contains(.visible) else { return nil }
        let frame = window.frame
        guard frame.width > 0, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) })
        else { return nil }
        if let right = screen.auxiliaryTopRightArea, let left = screen.auxiliaryTopLeftArea,
           frame.midX > left.maxX, frame.midX < right.minX { return nil }
        return frame
    }

    /// Shows a tick for a moment, the only sign of success once the popup has closed.
    func flashSaved() {
        let tick = NSImage(systemSymbolName: "checkmark", accessibilityDescription: L("status.saved"))
        tick?.isTemplate = true
        item.button?.image = tick
        if let button = item.button {
            NSAccessibility.post(element: button, notification: .announcementRequested,
                                 userInfo: [.announcement: L("status.saved"), .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.item.button?.image = self?.pin }
        }
    }

    @objc private func clicked() {
        guard let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) else {
            onClick()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: L("menu.settings") + "…", action: #selector(settings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func settings() { onSettings() }

    static func pinImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let parts = PinGlyph.parts(.menuBar, fitting: rect.insetBy(dx: 1, dy: 1))
            ctx.setFillColor(.black)
            ctx.addPath(parts.needle)
            ctx.addPath(parts.body)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
