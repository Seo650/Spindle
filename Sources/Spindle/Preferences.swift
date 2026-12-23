import AppKit
import ServiceManagement
import SpindleCore

/// Everything that survives a restart, apart from the draft.
@MainActor
final class Preferences: ObservableObject {
    @Published var folders: FolderChoice { didSet { save(folders, "folders") } }
    @Published var recents: RecentNotes { didSet { save(recents, "recents") } }
    @Published private(set) var hotkey: Hotkey { didSet { save(hotkey, "hotkey") } }
    @Published private(set) var hotkeyTaken = false
    @Published var addDate: Bool { didSet { env.defaults.set(addDate, forKey: "addDate") } }
    /// Vaults the user added by hand, for when Obsidian's own list cannot be found.
    @Published private(set) var manualVaults: [Vault] { didSet { save(manualVaults, "manualVaults") } }
    @Published private(set) var vaults: [Vault] = []
    @Published private(set) var opensAtLogin = false
    @Published private(set) var loginNeedsApproval = false

    let env: AppEnvironment
    let hotkeys: HotkeyCenter

    init(env: AppEnvironment, hotkeys: HotkeyCenter) {
        self.env = env
        self.hotkeys = hotkeys
        func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
            env.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        folders = load("folders", FolderChoice())
        recents = load("recents", RecentNotes())
        hotkey = load("hotkey", Hotkey.standard)
        manualVaults = load("manualVaults", [])
        addDate = env.defaults.object(forKey: "addDate") as? Bool ?? true
        refreshVaults()
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        env.defaults.set(data, forKey: key)
    }

    // MARK: Vaults

    func refreshVaults() {
        let found = VaultLocator.vaults(configURL: env.obsidianConfig)
        let paths = Set(found.map(\.path))
        let all = found + manualVaults.filter { !paths.contains($0.path) }
        if all != vaults { vaults = all }
    }

    func addVault(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !vaults.contains(where: { $0.path == path }) else { return }
        manualVaults.append(Vault(path: path))
        refreshVaults()
    }

    func removeManualVault(_ vault: Vault) {
        manualVaults.removeAll { $0.path == vault.path }
        refreshVaults()
    }

    func isManual(_ vault: Vault) -> Bool { manualVaults.contains { $0.path == vault.path } }

    // MARK: Shortcut

    func activateHotkey() { hotkeyTaken = !hotkeys.register(hotkey) }

    /// Keeps the old shortcut when the new one belongs to another app.
    @discardableResult
    func changeHotkey(to new: Hotkey) -> Bool {
        if hotkeys.register(new) {
            hotkey = new
            hotkeyTaken = false
            return true
        }
        activateHotkey()
        return false
    }

    /// While a new shortcut is being recorded the old one must reach the recorder instead of opening the popup.
    func suspendHotkey() { hotkeys.unregister() }

    // MARK: Login item

    func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        opensAtLogin = status == .enabled || status == .requiresApproval
        loginNeedsApproval = status == .requiresApproval
    }

    /// On by default, but only ever set once, so a later choice in Settings or System Settings is kept.
    func enableLoginItemOnFirstLaunch() {
        guard env.managesLoginItem, !env.defaults.bool(forKey: "loginItemInitialized") else { return }
        env.defaults.set(true, forKey: "loginItemInitialized")
        setOpensAtLogin(true)
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Spindle: login item change failed: \(error)")
        }
        refreshLoginItem()
    }
}
