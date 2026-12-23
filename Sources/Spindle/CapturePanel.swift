import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Takes the keyboard without activating Spindle, so the app underneath stays in front.
final class CapturePanel: NSPanel {
    var onShortcut: (Shortcut) -> Bool = { _ in false }

    enum Shortcut: Equatable { case save, appendToLatest, favorite(Int), pickFolder, settings, close }

    static let defaultSize = NSSize(width: 440, height: 320)
    static let cornerRadius: CGFloat = 14

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                   styleMask: [.nonactivatingPanel, .borderless, .resizable], backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        minSize = NSSize(width: 380, height: 240)
        maxSize = NSSize(width: 900, height: 900)
        title = "Spindle"
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let shortcut = Self.shortcut(for: event), onShortcut(shortcut) { return true }
        // There is no visible menu bar to provide these while another app is active.
        if let action = Self.editAction(for: event), NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private static func flags(_ event: NSEvent) -> NSEvent.ModifierFlags { event.modifierFlags.intersection(Hotkey.allowed) }

    /// What the key means with Command held. A Korean input source reports "ㅊ" for the plain key, but "c" here.
    private static func letter(_ event: NSEvent) -> String {
        (event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers ?? "").lowercased()
    }

    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    private static let keypad = [kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9]

    static func shortcut(for event: NSEvent) -> Shortcut? {
        let flags = flags(event), code = Int(event.keyCode)
        if code == kVK_Return || code == kVK_ANSI_KeypadEnter {
            return flags == .command ? .save : flags == [.command, .shift] ? .appendToLatest : nil
        }
        guard flags == .command else { return nil }
        if let index = digits.firstIndex(of: code) ?? keypad.firstIndex(of: code) { return .favorite(index) }
        switch letter(event) {
        case "o": return .pickFolder
        case ",": return .settings
        case "w": return .close
        default: return nil
        }
    }

    static func editAction(for event: NSEvent) -> Selector? {
        let flags = flags(event)
        if flags == [.command, .shift], letter(event) == "z" { return Selector(("redo:")) }
        guard flags == .command else { return nil }
        switch letter(event) {
        case "x": return #selector(NSText.cut(_:))
        case "c": return #selector(NSText.copy(_:))
        case "v": return #selector(NSText.paste(_:))
        case "a": return #selector(NSText.selectAll(_:))
        case "z": return Selector(("undo:"))
        default: return nil
        }
    }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let panel = CapturePanel()
    let model: CaptureModel
    private let defaults: UserDefaults
    private var outsideClicks: Any?
    private(set) var closedByFocusLossAt: TimeInterval = 0

    /// Screen frame of the menu bar icon, nil when it cannot be seen.
    var iconFrame: () -> NSRect? = { nil }

    init(model: CaptureModel) {
        self.model = model
        defaults = model.preferences.env.defaults
        super.init()

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.mask(radius: CapturePanel.cornerRadius)
        let host = NSHostingView(rootView: CaptureView(model: model, preferences: model.preferences))
        host.sizingOptions = []
        host.frame = background.bounds
        host.autoresizingMask = [.width, .height]
        background.addSubview(host)
        panel.contentView = background
        panel.delegate = self
        if let saved = defaults.string(forKey: "panelSize").map(NSSizeFromString), saved.width > 0 {
            panel.setContentSize(NSSize(width: min(max(saved.width, panel.minSize.width), panel.maxSize.width),
                                        height: min(max(saved.height, panel.minSize.height), panel.maxSize.height)))
        }
        panel.onShortcut = { [weak self] in self?.handle($0) ?? false }
        model.close = { [weak self] in self?.close() }
        model.reopen = { [weak self] in self?.show() }
    }

    var isOpen: Bool { panel.isVisible }

    func toggle() { isOpen ? close() : show() }

    func show() {
        guard !isOpen else { panel.makeKey(); return }
        model.prepareToOpen()
        place()
        // Closing the settings window hides the app to give the focus back; a hidden app shows no panels.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.orderFrontRegardless()
        panel.makeKey()
        if !model.isPickingFolder { model.focusEditor() }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeFromOutside() }
        }
    }

    func close() {
        guard isOpen else { return }
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        defaults.set(NSStringFromSize(panel.frame.size), forKey: "panelSize")
        // Commits the text being composed, so it has to run while the panel still has the input focus.
        model.didClose()
        panel.orderOut(nil)
    }

    private func closeFromOutside() {
        guard isOpen else { return }
        closedByFocusLossAt = ProcessInfo.processInfo.systemUptime
        close()
    }

    func windowDidResignKey(_ notification: Notification) {
        // Wait a turn: an attached menu may take the focus for a moment.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen, !self.panel.isKeyWindow else { return }
            self.closeFromOutside()
        }
    }

    private func handle(_ shortcut: CapturePanel.Shortcut) -> Bool {
        switch shortcut {
        case .save: if model.isPickingFolder { model.chooseHighlighted() } else { model.save() }
        case .appendToLatest: model.appendToLatest()
        case .favorite(let index): model.pickFavorite(index)
        case .pickFolder: model.isPickingFolder ? model.stopPicking() : model.startPicking()
        case .settings: model.openSettings()
        case .close: close()
        }
        return true
    }

    // MARK: Position

    private func place() {
        let icon = iconFrame()
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let anchored = icon.flatMap { frame in screen.frame.intersects(frame) ? frame : nil }
        panel.setFrame(Self.frame(size: panel.frame.size, icon: anchored, visible: screen.visibleFrame), display: false)
    }

    /// Below the icon, kept on screen. Top centre when the icon is hidden behind the notch or on another screen.
    static func frame(size: NSSize, icon: NSRect?, visible: NSRect) -> NSRect {
        let margin: CGFloat = 8, gap: CGFloat = 6
        let size = NSSize(width: min(size.width, visible.width - margin * 2), height: min(size.height, visible.height - margin * 2))
        let x = (icon?.midX ?? visible.midX) - size.width / 2
        let top = min(icon?.minY ?? visible.maxY, visible.maxY) - gap
        return NSRect(x: max(visible.minX + margin, min(x, visible.maxX - margin - size.width)),
                      y: max(visible.minY + margin, top - size.height), width: size.width, height: size.height).integral
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
