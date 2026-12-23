import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A rounded field that shows the global shortcut and records a new one while clicked.
struct ShortcutRecorder: NSViewRepresentable {
    @ObservedObject private var preferences: Preferences
    private let taken: Binding<Bool>?

    /// - Parameter taken: set to true when `preferences.changeHotkey(to:)` refuses a combination, false otherwise.
    init(preferences: Preferences, taken: Binding<Bool>? = nil) {
        _preferences = ObservedObject(wrappedValue: preferences)
        self.taken = taken
    }

    func makeNSView(context: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView(preferences: preferences)
        view.onTakenChange = { [taken] value in taken?.wrappedValue = value }
        return view
    }

    func updateNSView(_ nsView: ShortcutRecorderView, context: Context) {
        nsView.onTakenChange = { [taken] value in taken?.wrappedValue = value }
        nsView.refresh()
    }
}

/// The AppKit view behind `ShortcutRecorder`.
@MainActor
final class ShortcutRecorderView: NSView {
    private let preferences: Preferences
    var onTakenChange: ((Bool) -> Void)?

    private(set) var isRecording = false
    private var observing = false
    private var announced = ""

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("ShortcutRecorderView is created in code only") }

    private var displayText: String {
        isRecording ? L("settings.shortcut.recording") : preferences.hotkey.display
    }

    /// Redraws for the current shortcut, or for the recording prompt.
    func refresh() {
        needsDisplay = true
        let text = displayText
        if !announced.isEmpty, announced != text {
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
        announced = text
    }

    // MARK: Focus and drawing

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        cancel()
        needsDisplay = true
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { cancel() }
        super.viewWillMove(toWindow: newWindow)
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.14) : NSColor.textBackgroundColor).setFill()
        outline.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        outline.lineWidth = isRecording ? 1.5 : 1
        outline.stroke()

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: isRecording ? 11 : 13),
            .foregroundColor: isRecording ? NSColor.secondaryLabelColor : NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let text = NSAttributedString(string: displayText, attributes: attributes)
        let height = text.size().height
        text.draw(in: NSRect(x: 5, y: (bounds.height - height) / 2, width: bounds.width - 10, height: height))
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { L("settings.shortcut") }
    override func accessibilityValue() -> Any? { displayText }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        beginRecording()
        return true
    }

    // MARK: Input

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        if isRecording {
            handle(event)
            return
        }
        if isSpace(event) {
            beginRecording()
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        if isRecording {
            handle(event)
            return true
        }
        if window?.firstResponder === self, isSpace(event) {
            beginRecording()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func isSpace(_ event: NSEvent) -> Bool {
        event.keyCode == UInt16(kVK_Space) && event.modifierFlags.intersection(Hotkey.allowed).isEmpty
    }

    // MARK: Recording

    private func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        onTakenChange?(false)
        preferences.suspendHotkey()
        observeDismissals()
        refresh()
    }

    /// Esc without modifiers.
    private func cancel() {
        guard isRecording else { return }
        stopRecording()
        preferences.activateHotkey()
        refresh()
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(Hotkey.allowed)
        if event.keyCode == UInt16(kVK_Escape), flags.isEmpty {
            cancel()
            return
        }
        guard let hotkey = Hotkey(event: event) else {
            NSSound.beep()
            return
        }
        stopRecording()
        if preferences.changeHotkey(to: hotkey) {
            onTakenChange?(false)
        } else {
            onTakenChange?(true)
            preferences.activateHotkey()
        }
        refresh()
    }

    private func stopRecording() {
        isRecording = false
        removeDismissalObservers()
    }

    // MARK: Leaving the field ends recording

    private func observeDismissals() {
        removeDismissalObservers()
        let center = NotificationCenter.default
        let selector = #selector(dismissalNotification(_:))
        if let window {
            center.addObserver(self, selector: selector, name: NSWindow.didResignKeyNotification, object: window)
            center.addObserver(self, selector: selector, name: NSWindow.willCloseNotification, object: window)
        }
        center.addObserver(self, selector: selector, name: NSApplication.didResignActiveNotification, object: NSApp)
        observing = true
    }

    private func removeDismissalObservers() {
        guard observing else { return }
        NotificationCenter.default.removeObserver(self)
        observing = false
    }

    @objc private func dismissalNotification(_ notification: Notification) {
        cancel()
    }
}
