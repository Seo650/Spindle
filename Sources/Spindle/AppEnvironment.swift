import Foundation
import SpindleCore

/// Where the app reads and keeps its state. Debug builds can point everything at a scratch folder
/// so a test run never touches the real settings, draft or vault.
struct AppEnvironment {
    var defaults: UserDefaults
    var obsidianConfig: URL
    var supportDirectory: URL
    /// Test runs must not add themselves to the login items.
    var managesLoginItem = false

    static let live = AppEnvironment(
        defaults: .standard,
        obsidianConfig: VaultLocator.defaultConfigURL,
        supportDirectory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Spindle", isDirectory: true),
        managesLoginItem: true
    )

    var draftURL: URL { supportDirectory.appendingPathComponent("draft.md") }
}
