#if DEBUG
import AppKit
import Carbon.HIToolbox
import SpindleCore

/// `Spindle --self-check DIR` drives the real popup with real key events against a throwaway vault in DIR,
/// prints PASS/FAIL lines, writes screenshots to DIR/shots and exits. Never touches the real settings or vault.
@MainActor
final class SelfCheck {
    let env: AppEnvironment
    private let dir: URL
    private let vault: URL
    private var failures = 0
    private var app: AppDelegate!
    private static let suite = "io.github.seo650.spindle.selfcheck"

    init?(arguments: [String]) {
        guard let i = arguments.firstIndex(of: "--self-check"), arguments.indices.contains(i + 1),
              let defaults = UserDefaults(suiteName: Self.suite) else { return nil }
        defaults.removePersistentDomain(forName: Self.suite)
        dir = URL(fileURLWithPath: arguments[i + 1], isDirectory: true).standardizedFileURL
        vault = dir.appendingPathComponent("시험 보관함", isDirectory: true)
        env = AppEnvironment(defaults: defaults, obsidianConfig: dir.appendingPathComponent("obsidian.json"),
                             supportDirectory: dir.appendingPathComponent("support", isDirectory: true))
        do {
            for folder in ["Inbox", "수업/건축역학", "수업/設計", "Projects/Spindle", ".obsidian/plugins"] {
                try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true)
            }
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("shots"), withIntermediateDirectories: true)
            let config = ["vaults": ["abc": ["path": vault.path, "ts": 1, "open": true] as [String: Any]]]
            try JSONSerialization.data(withJSONObject: config).write(to: env.obsidianConfig)
        } catch {
            print("FAIL setup \(error)")
            return nil
        }
    }

    func run(_ app: AppDelegate) {
        self.app = app
        setbuf(stdout, nil)
        Task {
            // The Cmd-X check goes through the real clipboard; put its content back afterwards.
            let board = NSPasteboard.general
            let saved = (board.pasteboardItems ?? []).map { item in
                let copy = NSPasteboardItem()
                for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
                return copy
            }
            await steps()
            board.clearContents()
            board.writeObjects(saved)
            env.defaults.removePersistentDomain(forName: Self.suite)
            print(failures == 0 ? "RESULT ok" : "RESULT \(failures) failed")
            exit(failures == 0 ? 0 : 1)
        }
    }

    // MARK: Tools

    private func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if !ok { failures += 1 }
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  -> " + detail()))
    }

    private func pause(_ seconds: Double = 0.15) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func wait(_ limit: Double = 5, _ done: () -> Bool) async {
        let end = Date().addingTimeInterval(limit)
        while !done(), Date() < end { await pause(0.03) }
    }

    /// Goes through NSApp.sendEvent, the same path a real key press takes once it reaches the app.
    private func key(_ code: Int, _ flags: NSEvent.ModifierFlags = [], _ chars: String = "") {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: panel.windowNumber, context: nil, characters: chars,
                                            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code)) {
                NSApp.sendEvent(event)
            }
        }
    }

    private func type(_ text: String) {
        (panel.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// NSApp.isActive is no use here: current macOS reports true while a non-activating panel has the keyboard.
    private var otherAppInFront: Bool {
        let space = NSWorkspace.shared
        return space.frontmostApplication?.processIdentifier != getpid() && space.menuBarOwningApplication?.processIdentifier != getpid()
    }
    private var focusState: String {
        "visible \(panel.isVisible) key \(panel.isKeyWindow) active \(NSApp.isActive) hidden \(NSApp.isHidden) front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")"
    }
    private var panel: CapturePanel { app.panel.panel }
    private var editor: EditorTextView? { app.model.editor.textView }
    private func files(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent(folder).path)) ?? [])
            .map(\.precomposedStringWithCanonicalMapping).sorted()
    }
    private func read(_ path: String) -> String { (try? String(contentsOf: vault.appendingPathComponent(path), encoding: .utf8)) ?? "<none>" }

    private func shot(_ name: String, dark: Bool = false) async {
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        await pause(0.25)
        guard let view = panel.contentView?.subviews.first,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let out = rep.copy() as? NSBitmapImageRep else { return }
        rep.size = view.bounds.size
        out.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        // The blur behind the window is not part of a cached view, so put a plain backdrop under it.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.965, alpha: 1)).setFill()
        NSBezierPath(roundedRect: view.bounds, xRadius: 14, yRadius: 14).fill()
        rep.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        try? out.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("shots/\(name).png"))
        panel.appearance = nil
    }

    // MARK: Steps

    private func steps() async {
        let day = { () -> String in
            var c = Calendar(identifier: .gregorian); c.timeZone = .current
            return NoteText.dayString(Date(), calendar: c)
        }()
        let model = app.model!, prefs = app.preferences!

        await wait { self.panel.isVisible }
        await pause(0.4)
        check("first launch opens the popup", panel.isVisible)
        check("first launch asks for a folder", model.isPickingFolder)
        check("no Dock icon, not in Cmd-Tab (accessory)", NSApp.activationPolicy() == .accessory)
        check("popup takes the keyboard", panel.isKeyWindow)
        check("the app in front stays in front", otherAppInFront, focusState)
        check("shortcut registered", !prefs.hotkeyTaken && prefs.hotkey.display == "⌃⌥N", prefs.hotkey.display)

        await wait { !model.matches.isEmpty }
        check("folders found, hidden ones skipped", model.matches.count == 7 && !model.matches.contains { $0.relativePath.hasPrefix(".") },
              "\(model.matches.map(\.relativePath))")
        await shot("1-first-run")
        check("search field has the focus", panel.firstResponder is NSTextView && panel.firstResponder !== editor, "\(String(describing: panel.firstResponder))")
        type("inb")
        await pause()
        check("search narrows the list", model.matches.map(\.relativePath) == ["Inbox"], "\(model.matches.map(\.relativePath))")
        key(kVK_Return, [], "\r")
        await pause()
        check("Return picks the folder and makes it the default", prefs.folders.defaultFolder?.relativePath == "Inbox" && !model.isPickingFolder)
        check("focus goes back to the editor", panel.firstResponder === editor)

        // Guide
        let guide = editor?.string ?? ""
        check("first note is the guide, with the real shortcut", guide.contains("⌃⌥N") && guide.hasPrefix("# ") && !guide.contains("%@"), guide)
        check("guide is selected", editor?.selectedRange().length == (guide as NSString).length)
        await shot("0-guide")
        key(kVK_Escape, [], "\u{1b}"); await pause()
        app.panel.show(); await pause()
        check("untouched guide stays and is selected again", editor?.string == guide && editor?.selectedRange().length == (guide as NSString).length)

        // New note
        type("# 첫 메모\n\n- [ ] 할 일\n**굵게** 그리고 `코드` #태그 [[링크]]\n> 인용")
        await pause()
        await shot("2-new-light")
        await shot("3-new-dark", dark: true)
        key(kVK_Return, .command, "\r")
        await wait { !self.panel.isVisible }
        check("Cmd-Return saves and closes", files("Inbox") == ["첫 메모.md"] && !panel.isVisible, "\(files("Inbox")) \(model.message ?? "")")
        check("date property and text are intact",
              read("Inbox/첫 메모.md") == "---\ndate: \(day)\n---\n\n# 첫 메모\n\n- [ ] 할 일\n**굵게** 그리고 `코드` #태그 [[링크]]\n> 인용\n", read("Inbox/첫 메모.md"))

        // Same title, unfinished Hangul syllable
        app.panel.show(); await pause()
        check("popup is empty after saving", editor?.string == "" && model.isBlank)
        type("첫 메")
        editor?.setMarkedText("모", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        await pause()
        check("a syllable is being composed", editor?.hasMarkedText() == true)
        key(kVK_Return, .command, "\r")
        await wait { !self.panel.isVisible }
        check("unfinished syllable is saved, same title gets a number", files("Inbox") == ["첫 메모 2.md", "첫 메모.md"] && read("Inbox/첫 메모 2.md").hasSuffix("첫 메모\n"),
              "\(files("Inbox")) \(read("Inbox/첫 메모 2.md"))")

        // Draft
        app.panel.show(); await pause()
        type("쓰다 만 글")
        await pause()
        key(kVK_Escape, [], "\u{1b}")
        await pause()
        check("Esc closes", !panel.isVisible)
        check("draft is on disk", (try? String(contentsOf: env.draftURL, encoding: .utf8)) == "쓰다 만 글")
        app.panel.show(); await pause()
        check("draft is back when reopened", editor?.string == "쓰다 만 글")

        // Editing shortcuts
        key(kVK_ANSI_A, .command, "a"); key(kVK_ANSI_X, .command, "x")
        await pause()
        check("Cmd-A and Cmd-X work", editor?.string == "" && NSPasteboard.general.string(forType: .string) == "쓰다 만 글")
        key(kVK_ANSI_V, .command, "v"); await pause()
        check("Cmd-V works", editor?.string == "쓰다 만 글")
        // Cut and paste above may form one undo group, so undo a change that cannot be confused with them.
        type("X"); await pause()
        key(kVK_ANSI_Z, .command, "z"); await pause()
        check("Cmd-Z works", editor?.string.contains("X") == false, editor?.string ?? "")
        key(kVK_ANSI_Z, [.command, .shift], "Z"); await pause()
        check("Shift-Cmd-Z works", editor?.string.contains("X") == true, editor?.string ?? "")
        editor?.selectAll(nil); type("쓰다 만 글"); await pause()

        // Append to the latest, twice on another day
        let latest = vault.appendingPathComponent("Inbox/첫 메모 2.md")
        try? "---\ndate: 2026-01-02\n---\n\n옛 글".write(to: latest, atomically: false, encoding: .utf8)
        key(kVK_Return, [.command, .shift], "\r")
        await wait { !self.panel.isVisible }
        app.panel.show(); await pause()
        type("한 번 더")
        await pause()
        model.mode = .append
        await shot("4-append")
        key(kVK_Return, .command, "\r")
        await wait { !self.panel.isVisible }
        let expected = "---\ndate: 2026-01-02\n---\n\n옛 글\n\n### \(day) \(L("append.suffix"))\n쓰다 만 글\n\n한 번 더\n"
        check("append adds one heading per day at the end", read("Inbox/첫 메모 2.md") == expected, read("Inbox/첫 메모 2.md"))
        check("draft file is gone after saving", !FileManager.default.fileExists(atPath: env.draftURL.path))

        // Closing while an append is still being saved must not leave the next note in append mode
        app.panel.show(); await pause()
        type("저장 중에 닫기"); model.mode = .append
        model.save(); app.panel.close()
        await wait { !model.isSaving }
        app.panel.show(); await pause()
        check("closing during a save resets to a new note", model.mode == .new && editor?.string == "")
        app.panel.close(); await pause()

        // Folders
        app.panel.show(); await pause()
        check("popup starts as a new note again", model.mode == .new)
        key(kVK_ANSI_O, .command, "o")
        await wait { model.isPickingFolder && !model.isLoadingFolders }
        await pause()
        type("건축")
        await pause()
        await shot("5-search")
        key(kVK_Return, [], "\r"); await pause()
        let mechanics = prefs.folders.current
        check("one-time folder does not change the default", mechanics?.relativePath == "수업/건축역학" && prefs.folders.defaultFolder?.relativePath == "Inbox")
        if let mechanics { prefs.folders.toggleFavorite(mechanics) }
        if let inbox = prefs.folders.defaultFolder { prefs.folders.toggleFavorite(inbox) }
        type("모멘트 정리")
        await pause()
        await shot("6-favorites")
        key(kVK_ANSI_2, .command, "2"); await pause()
        check("Cmd-2 picks the second favourite", prefs.folders.current?.relativePath == "Inbox")
        key(kVK_ANSI_1, .command, "1"); await pause()
        key(kVK_Return, .command, "\r")
        await wait { !self.panel.isVisible }
        check("note goes to the chosen folder", files("수업/건축역학") == ["모멘트 정리.md"], "\(files("수업/건축역학"))")
        check("next note goes to the default again", prefs.folders.current?.relativePath == "Inbox")

        // New folder from the search field
        app.panel.show(); await pause()
        key(kVK_ANSI_O, .command, "o")
        await wait { model.isPickingFolder && !model.isLoadingFolders }
        await pause()
        type("새 과목/과제"); await pause()
        check("creating is offered, nothing made yet", model.creatable?.relativePath == "새 과목/과제" && model.highlighted == model.creatable && files("새 과목").isEmpty)
        await shot("9-create")
        key(kVK_Return, [], "\r")
        await wait { !model.isPickingFolder }
        check("Return creates the folder and picks it", files("새 과목") == ["과제"] && prefs.folders.current?.relativePath == "새 과목/과제")
        key(kVK_Escape, [], "\u{1b}"); await pause()

        // Failure keeps the text
        try? FileManager.default.moveItem(at: vault.appendingPathComponent("Inbox"), to: vault.appendingPathComponent("Moved"))
        app.panel.show(); await pause()
        type("잃으면 안 되는 글")
        await pause()
        key(kVK_Return, .command, "\r")
        await wait { model.message != nil }
        check("missing folder: message shown, text kept, folder not recreated",
              panel.isVisible && model.message != nil && editor?.string == "잃으면 안 되는 글" && files("Inbox").isEmpty && editor?.isEditable == true)
        await shot("7-error")
        try? FileManager.default.moveItem(at: vault.appendingPathComponent("Moved"), to: vault.appendingPathComponent("Inbox"))
        key(kVK_Return, .command, "\r")
        await wait { !self.panel.isVisible }
        check("saving again works", files("Inbox").contains("잃으면 안 되는 글.md"))

        // A folder picked without writing anything does not carry over
        app.panel.show(); await pause()
        key(kVK_ANSI_1, .command, "1"); await pause()
        key(kVK_Escape, [], "\u{1b}"); await pause()
        check("folder picked for an empty note is forgotten", prefs.folders.current?.relativePath == "Inbox")

        // The last note is gone: say so instead of appending to an older one
        try? FileManager.default.removeItem(at: vault.appendingPathComponent("Inbox/잃으면 안 되는 글.md"))
        let older = read("수업/건축역학/모멘트 정리.md")
        app.panel.show(); await pause()
        type("엉뚱한 곳에 가면 안 됨")
        key(kVK_Return, [.command, .shift], "\r")
        await wait { model.message != nil }
        check("last note deleted: message shown, older note untouched",
              panel.isVisible && model.message != nil && editor?.string == "엉뚱한 곳에 가면 안 됨" && read("수업/건축역학/모멘트 정리.md") == older)
        key(kVK_ANSI_A, .command, "a"); key(kVK_Delete, [], "\u{7f}")
        key(kVK_Escape, [], "\u{1b}"); await pause()

        // Position
        let icon = app.status.visibleFrame
        app.panel.show(); await pause()
        if let icon {
            check("popup hangs below the icon", panel.frame.maxY <= icon.minY && abs(panel.frame.midX - icon.midX) < panel.frame.width, "\(panel.frame) \(icon)")
        } else {
            let visible = NSScreen.main?.visibleFrame ?? .zero
            check("icon hidden: popup is at the top centre", abs(panel.frame.midX - visible.midX) < 2, "\(panel.frame)")
        }
        print("INFO icon \(icon.map { NSStringFromRect($0) } ?? "not visible"), popup \(NSStringFromRect(panel.frame))")
        key(kVK_ANSI_W, .command, "w"); await pause()
        check("Cmd-W closes", !panel.isVisible)

        // Speed
        var times: [Double] = []
        for _ in 0..<10 {
            let start = ProcessInfo.processInfo.systemUptime
            app.panel.show()
            panel.displayIfNeeded()
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            app.panel.close()
            await pause(0.05)
        }
        let median = times.sorted()[5]
        check("opens fast", median < 100, "\(median) ms")
        print(String(format: "INFO opening takes %.1f ms (median of 10)", median))

        // Settings
        app.settings.show(); await pause(0.8)
        let window = NSApp.windows.first { $0 !== self.panel && $0.isVisible && $0.styleMask.contains(.titled) }
        check("settings window opens, still no Dock icon", window != nil && NSApp.activationPolicy() == .accessory)
        if let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("shots/8-settings.png"))
        }
        window?.close(); await pause(0.4)
        print("INFO after settings: \(focusState)")
        app.panel.show(); await pause(0.3)
        check("popup still works after settings were closed", panel.isVisible && panel.isKeyWindow && otherAppInFront, focusState)
        app.panel.close()
    }
}
#endif
