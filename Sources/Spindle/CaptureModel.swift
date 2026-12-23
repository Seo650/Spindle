import AppKit
import Combine
import SpindleCore

@MainActor
final class CaptureModel: ObservableObject {
    enum Mode: Hashable { case new, append }
    enum Target: Sendable { case new(FolderRef), append(RecentNote) }

    @Published var mode: Mode = .new
    @Published var appendTarget: RecentNote?
    @Published private(set) var recentNotes: [RecentNote] = []
    @Published private(set) var message: String?
    @Published private(set) var isSaving = false
    @Published private(set) var isBlank = true

    @Published private(set) var isPickingFolder = false
    @Published var query = "" { didSet { if query != oldValue { message = nil; filterFolders() } } }
    @Published private(set) var matches: [FolderRef] = []
    @Published private(set) var highlighted: FolderRef?
    /// Offered at the end of the list when no folder has the typed name.
    @Published private(set) var creatable: FolderRef?
    @Published private(set) var hasObsidian = false
    @Published private(set) var isLoadingFolders = false
    private var allFolders: [FolderRef] = []

    let preferences: Preferences
    let editor = EditorHandle()
    private(set) var draft = ""
    private var draftTimer: Timer?

    /// Wired by the panel controller.
    var close: () -> Void = {}
    var reopen: () -> Void = {}
    var openSettings: () -> Void = {}
    var didSave: () -> Void = {}

    private let store = NoteStore()

    init(preferences: Preferences) {
        self.preferences = preferences
        draft = (try? String(contentsOf: preferences.env.draftURL, encoding: .utf8)) ?? ""
        isBlank = NoteText.isBlank(draft)
        showGuideOnce()
    }

    // MARK: First-run guide

    /// The very first note is a short guide. It stays until something is written over it.
    private func showGuideOnce() {
        let defaults = preferences.env.defaults
        guard isBlank, defaults.string(forKey: "guide") == nil else { return }
        draft = LF("welcome.note", preferences.hotkey.display)
        defaults.set(draft, forKey: "guide")
        isBlank = false
    }

    private var showsUntouchedGuide: Bool { !isBlank && draft == preferences.env.defaults.string(forKey: "guide") }

    /// The untouched guide is selected, so typing replaces it.
    func focusEditor() { editor.focus(selectingAll: showsUntouchedGuide) }

    // MARK: Opening and closing

    func prepareToOpen() {
        preferences.refreshVaults()
        hasObsidian = ObsidianLink.vault("").flatMap(NSWorkspace.shared.urlForApplication(toOpen:)) != nil
        recentNotes = preferences.recents.existing()
        if let target = appendTarget, !recentNotes.contains(target) { appendTarget = nil }
        if recentNotes.isEmpty { mode = .new }
        if preferences.folders.current == nil { startPicking() }
    }

    func didClose() {
        // A draft in progress keeps its folder; the mode always starts over as a new note.
        if let text = editor.committedText() { draft = text }
        saveDraft()
        stopPicking(focusEditor: false)
        if !isSaving {
            // Nothing written: a folder picked for "this note only" must not wait for the next one.
            if NoteText.isBlank(draft) { preferences.folders.noteSaved() }
            message = nil
            mode = .new
            appendTarget = nil
        }
    }

    // MARK: Draft

    func textChanged(_ text: String) {
        draft = text
        let blank = NoteText.isBlank(text)
        if blank != isBlank { isBlank = blank }
        if message != nil { message = nil }
        draftTimer?.invalidate()
        draftTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveDraft() }
        }
    }

    func saveDraft() {
        draftTimer?.invalidate()
        draftTimer = nil
        let url = preferences.env.draftURL
        let files = FileManager.default
        if NoteText.isBlank(draft) {
            try? files.removeItem(at: url)
            return
        }
        do {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(draft.utf8).write(to: url, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            NSLog("Spindle: draft not saved: \(error)")
        }
    }

    // MARK: Saving

    func save() {
        switch mode {
        case .append:
            guard let note = appendTarget ?? recentNotes.first else { message = L("error.noRecent"); return }
            write(.append(note))
        case .new:
            guard let folder = preferences.folders.current else { startPicking(); return }
            write(.new(folder))
        }
    }

    func appendToLatest() {
        // The very last note, even if it is gone: falling back to an older one would put the text in the wrong place unnoticed.
        guard let note = preferences.recents.notes.first else { message = L("error.noRecent"); return }
        write(.append(note))
    }

    private func write(_ target: Target) {
        guard !isSaving else { return }
        if let text = editor.committedText() { draft = text }
        guard !NoteText.isBlank(draft) else { close(); return }
        stopPicking(focusEditor: false)
        saveDraft()

        isSaving = true
        message = nil
        editor.setEditable(false)
        let text = draft, store = store, addDate = preferences.addDate, suffix = L("append.suffix")
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = .current
                    switch target {
                    case .new(let folder):
                        return try store.create(text: text, in: folder, addDate: addDate, now: Date(), calendar: calendar)
                    case .append(let note):
                        try store.append(text: text, to: note.url, headingSuffix: suffix, now: Date(), calendar: calendar)
                        return note.url
                    }
                }
            }.value
            finish(result, target)
        }
    }

    private func finish(_ result: Result<URL, Error>, _ target: Target) {
        isSaving = false
        editor.setEditable(true)
        switch result {
        case .success(let url):
            preferences.recents.touch(url)
            if case .new = target { preferences.folders.noteSaved() }
            draft = ""
            isBlank = true
            // Closing the popup during a save skips this in didClose(); without it the next new note would be appended.
            mode = .new
            appendTarget = nil
            editor.replaceText("")
            saveDraft()
            close()
            didSave()
        case .failure(let error):
            // The text stays in the editor and in the draft file, so nothing typed is lost.
            message = Self.describe(error)
            if case .append(let note) = target, case NoteStoreError.noteMissing? = error as? NoteStoreError {
                preferences.recents.notes.removeAll { $0 == note }
                recentNotes = preferences.recents.existing()
                appendTarget = nil
                if recentNotes.isEmpty { mode = .new }
            }
            NSSound.beep()
            reopen()
        }
    }

    static func describe(_ error: Error) -> String {
        guard let error = error as? NoteStoreError else { return LF("error.io", error.localizedDescription) }
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        switch error {
        case .emptyNote: return L("error.empty")
        case .folderMissing(let path): return LF("error.folderMissing", name(path))
        case .noteMissing(let path): return LF("error.noteMissing", name(path))
        case .permissionDenied(let path): return LF("error.permission", name(path))
        case .notUTF8(let path): return LF("error.notUTF8", name(path))
        case .io(let detail): return LF("error.io", detail)
        }
    }

    // MARK: Folders

    func pickFavorite(_ index: Int) {
        guard preferences.folders.favorites.indices.contains(index) else { NSSound.beep(); return }
        mode = .new
        choose(preferences.folders.favorites[index])
    }

    func startPicking() {
        mode = .new
        query = ""
        isPickingFolder = true
        filterFolders()
        loadFolders()
    }

    func stopPicking(focusEditor: Bool = true) {
        guard isPickingFolder else { return }
        isPickingFolder = false
        if focusEditor { DispatchQueue.main.async { self.focusEditor() } }
    }

    func moveHighlight(_ step: Int) {
        let rows = matches + [creatable].compactMap { $0 }
        guard !rows.isEmpty else { return }
        let now = highlighted.flatMap(rows.firstIndex(of:)) ?? -1
        highlighted = rows[max(0, min(rows.count - 1, now + step))]
    }

    func chooseHighlighted() {
        guard let highlighted else { NSSound.beep(); return }
        if highlighted == creatable { create(highlighted) } else { choose(highlighted) }
    }

    func create(_ folder: FolderRef) {
        let store = store
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try store.createFolder(folder) }.value
                choose(folder)
            } catch {
                message = Self.describe(error)
                NSSound.beep()
            }
        }
    }

    // MARK: Obsidian

    /// The note being appended to, otherwise the vault of the chosen folder. The draft stays in the popup.
    func openObsidian() {
        let note = mode == .append ? appendTarget ?? recentNotes.first : nil
        let vault = (preferences.folders.current?.vaultPath ?? preferences.vaults.first?.path).map { Vault(path: $0).name }
        guard let url = note.flatMap({ ObsidianLink.note($0.path) }) ?? vault.flatMap(ObsidianLink.vault) else { return }
        close()
        NSWorkspace.shared.open(url)
    }

    func choose(_ folder: FolderRef) {
        preferences.folders.select(folder)
        message = nil
        if isPickingFolder { stopPicking() } else { focusEditor() }
    }

    private func loadFolders() {
        let vaults = preferences.vaults
        isLoadingFolders = true
        Task {
            allFolders = await Task.detached(priority: .userInitiated) { vaults.flatMap { FolderIndex.folders(in: $0) } }.value
            isLoadingFolders = false
            filterFolders()
        }
    }

    private func filterFolders() {
        matches = FolderIndex.filter(allFolders, query: query)
        let vault = preferences.folders.current?.vaultPath ?? preferences.vaults.first?.path
        creatable = isLoadingFolders && allFolders.isEmpty ? nil
            : vault.flatMap { FolderIndex.newFolder(path: query, inVault: $0, existing: allFolders) }
        if query.isEmpty, let current = preferences.folders.current, matches.contains(current) {
            highlighted = current
        } else {
            highlighted = matches.first ?? creatable
        }
    }
}
