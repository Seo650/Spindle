import AppKit
import SpindleCore
import SwiftUI

/// Lets the model reach the text view without SwiftUI rebuilding it on every keystroke.
@MainActor
final class EditorHandle {
    fileprivate(set) weak var textView: EditorTextView?

    /// Ends any unfinished Hangul or kana composition first, so the last syllable is never lost.
    func committedText() -> String? {
        guard let textView else { return nil }
        if textView.hasMarkedText() {
            textView.unmarkText()
            textView.inputContext?.discardMarkedText()
        }
        return textView.string
    }

    func replaceText(_ text: String) {
        guard let textView, textView.string != text else { return }
        textView.inputContext?.discardMarkedText()
        textView.string = text
        textView.undoManager?.removeAllActions()
        textView.restyle()
        textView.needsDisplay = true
    }

    func setEditable(_ on: Bool) { textView?.isEditable = on }

    func focus(selectingAll: Bool = false) {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
        if selectingAll {
            textView.selectAll(nil)
            textView.scrollToBeginningOfDocument(nil)
        }
    }
}

struct MarkdownEditor: NSViewRepresentable {
    let handle: EditorHandle
    let initialText: String
    let placeholder: String
    let onChange: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)

        let view = EditorTextView(frame: .zero, textContainer: container)
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 10, height: 10)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // Any of these would silently rewrite Markdown syntax.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.usesFindBar = false
        view.placeholder = placeholder
        view.setAccessibilityLabel(placeholder)
        view.string = initialText
        view.restyle()

        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        handle.textView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        guard let view = scroll.documentView as? EditorTextView else { return }
        view.onCancel = onCancel
        if view.placeholder != placeholder {
            view.placeholder = placeholder
            view.setAccessibilityLabel(placeholder)
            view.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void = { _ in }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? EditorTextView else { return }
            view.restyle()
            onChange(view.string)
        }
    }
}

final class EditorTextView: NSTextView {
    var placeholder = ""
    var onCancel: () -> Void = {}

    static let bodyFont = NSFont.systemFont(ofSize: 14)
    private static let paragraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        return p
    }()
    private static let base: [NSAttributedString.Key: Any] = [
        .font: bodyFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph
    ]

    /// Esc arrives here only after the input method has had its turn, so cancelling a kana conversion
    /// does not close the popup.
    override func cancelOperation(_ sender: Any?) { onCancel() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !hasMarkedText() else { return }
        let origin = NSPoint(x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 5), y: textContainerInset.height)
        placeholder.draw(at: origin, withAttributes: [.font: Self.bodyFont, .foregroundColor: NSColor.placeholderTextColor])
    }

    func restyle() {
        // Touching attributes in the middle of a composition breaks Hangul and kana input.
        guard !hasMarkedText(), let storage = textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(Self.base, range: whole)
        let spans = MarkdownSpans.spans(in: storage.string).filter { NSMaxRange($0.range) <= storage.length }
        // Markers last, or the colour of the code and quote around them would cover theirs.
        for span in spans where span.kind != .syntax { apply(span, to: storage) }
        for span in spans where span.kind == .syntax { apply(span, to: storage) }
        storage.endEditing()
        typingAttributes = Self.base
        // Keep the size while typing on inside a heading; otherwise new letters flicker small, then large.
        let caret = selectedRange().location
        if caret > 0, caret <= storage.length, (storage.string as NSString).character(at: caret - 1) != 10,
           let font = storage.attribute(.font, at: caret - 1, effectiveRange: nil) as? NSFont, font.pointSize > Self.bodyFont.pointSize {
            typingAttributes[.font] = font
        }
    }

    private func apply(_ span: MarkdownSpan, to storage: NSTextStorage) {
        func color(_ c: NSColor) { storage.addAttribute(.foregroundColor, value: c, range: span.range) }
        func font(_ change: (NSFont) -> NSFont) {
            storage.enumerateAttribute(.font, in: span.range) { value, range, _ in
                storage.addAttribute(.font, value: change(value as? NSFont ?? Self.bodyFont), range: range)
            }
        }
        switch span.kind {
        case .heading(let level):
            font { _ in .systemFont(ofSize: [20, 18, 16][min(level, 3) - 1], weight: .semibold) }
        case .bold:
            font { NSFontManager.shared.convert($0, toHaveTrait: .boldFontMask) }
        case .italic:
            // Hangul and kana have no italic face, so slant the glyphs instead of switching fonts.
            storage.addAttribute(.obliqueness, value: 0.18, range: span.range)
        case .code, .codeBlock:
            font { .monospacedSystemFont(ofSize: $0.pointSize - 1, weight: .regular) }
            color(.secondaryLabelColor)
        case .listMarker:
            color(.controlAccentColor)
        case .checkbox(let done):
            color(done ? .secondaryLabelColor : .controlAccentColor)
        case .quote:
            color(.secondaryLabelColor)
        case .link, .tag:
            color(.linkColor)
        case .syntax:
            color(.tertiaryLabelColor)
        }
    }
}
