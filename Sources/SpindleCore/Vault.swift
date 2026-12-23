import Foundation

public struct Vault: Codable, Hashable, Sendable {
    public var path: String

    public init(path: String) {
        self.path = path
    }

    /// Last path component of `path`.
    public var name: String {
        (path as NSString).lastPathComponent
    }
}

public enum VaultLocator {
    /// `~/Library/Application Support/obsidian/obsidian.json`
    public static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("obsidian", isDirectory: true)
            .appendingPathComponent("obsidian.json", isDirectory: false)
    }

    private struct Config: Decodable {
        struct Entry: Decodable {
            let path: String?
            let ts: Double?
            let open: Bool?
        }

        let vaults: [String: Entry]?
    }

    /// Reads Obsidian's `obsidian.json`. Missing or broken file -> `[]`.
    /// Open vaults first, then newest `ts` first, then path.
    /// Entries without a path, or whose folder does not exist, are dropped.
    public static func vaults(configURL: URL) -> [Vault] {
        guard
            let data = try? Data(contentsOf: configURL),
            let config = try? JSONDecoder().decode(Config.self, from: data),
            let entries = config.vaults
        else { return [] }

        let fm = FileManager.default
        var kept: [(vault: Vault, open: Bool, ts: Double)] = []
        for (_, entry) in entries {
            guard let path = entry.path, !path.isEmpty else { continue }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            kept.append((Vault(path: path), entry.open ?? false, entry.ts ?? 0))
        }

        return kept.sorted { a, b in
            if a.open != b.open { return a.open }
            if a.ts != b.ts { return a.ts > b.ts }
            return a.vault.path < b.vault.path
        }.map(\.vault)
    }
}

/// A folder is identified by its vault and relative path alone, so a saved favourite always equals the scanned folder.
public struct FolderRef: Codable, Hashable, Sendable {
    public var vaultPath: String
    /// "" = vault root; no leading/trailing slash; NFC.
    public var relativePath: String

    public init(vaultPath: String, relativePath: String) {
        self.vaultPath = vaultPath
        self.relativePath = relativePath
    }

    public var url: URL {
        let root = URL(fileURLWithPath: vaultPath, isDirectory: true)
        return relativePath.isEmpty ? root : root.appendingPathComponent(relativePath, isDirectory: true)
    }

    private var vaultName: String { (vaultPath as NSString).lastPathComponent }

    /// Last component of `relativePath`, or the vault name for the root.
    public var displayName: String {
        relativePath.isEmpty ? vaultName : (relativePath as NSString).lastPathComponent
    }

    /// "Vault name/relative/path", or just the vault name for the root.
    public var displayPath: String {
        relativePath.isEmpty ? vaultName : vaultName + "/" + relativePath
    }
}

public enum FolderIndex {
    /// Every folder of the vault including the root: root first, then `relativePath`
    /// by `localizedStandardCompare`. Dot-prefixed entries are skipped without descending;
    /// symlinks are not followed; packages are treated as folders. Stops looking after `limit` folders.
    public static func folders(in vault: Vault, limit: Int = 5000) -> [FolderRef] {
        guard limit > 0 else { return [] }

        let fm = FileManager.default
        var rootIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: vault.path, isDirectory: &rootIsDirectory), rootIsDirectory.boolValue else {
            return []
        }

        var results = [FolderRef(vaultPath: vault.path, relativePath: "")]
        // Breadth first, so that a huge tree is cut at its deepest folders, not at whole top-level ones.
        var next = 0
        while next < results.count, results.count < limit {
            let parent = results[next]
            next += 1
            guard let names = try? fm.contentsOfDirectory(atPath: parent.url.path) else { continue }
            for name in names.sorted() where !name.hasPrefix(".") {
                var info = stat()
                // lstat: a symlink is not followed, even when it points at a directory.
                guard lstat(parent.url.path + "/" + name, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else { continue }
                let relative = (parent.relativePath.isEmpty ? name : parent.relativePath + "/" + name)
                results.append(FolderRef(vaultPath: vault.path, relativePath: relative.precomposedStringWithCanonicalMapping))
                if results.count >= limit { break }
            }
        }

        results.sort { a, b in
            if a.relativePath.isEmpty != b.relativePath.isEmpty { return a.relativePath.isEmpty }
            let order = a.relativePath.localizedStandardCompare(b.relativePath)
            if order == .orderedSame { return a.relativePath < b.relativePath }
            return order == .orderedAscending
        }
        return results
    }

    /// The folder a typed path such as "Class/Homework" would create, counted from the vault root.
    /// nil when the name is unusable in Obsidian or the folder is already there.
    public static func newFolder(path: String, inVault vaultPath: String, existing: [FolderRef]) -> FolderRef? {
        let parts = path.precomposedStringWithCanonicalMapping.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let forbidden = CharacterSet(charactersIn: "\\:*?\"<>|#^[]").union(.controlCharacters)
        guard !parts.isEmpty, parts.allSatisfy({
            !$0.hasPrefix(".") && !$0.hasSuffix(".") && $0.utf8.count <= 200 && $0.rangeOfCharacter(from: forbidden) == nil
        }) else { return nil }
        let folder = FolderRef(vaultPath: vaultPath, relativePath: parts.joined(separator: "/"))
        let taken = existing.contains {
            $0.vaultPath == vaultPath && $0.relativePath.compare(folder.relativePath, options: .caseInsensitive) == .orderedSame
        }
        return taken ? nil : folder
    }

    /// Case-, diacritic- and width-insensitive filter. Every whitespace-separated term
    /// must occur in `displayPath`. Rank: displayName prefix > displayName contains > rest,
    /// stable inside each rank. Empty query returns the input unchanged.
    public static func filter(_ folders: [FolderRef], query: String) -> [FolderRef] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = trimmed.split(whereSeparator: { $0.isWhitespace })
            .map { String($0).precomposedStringWithCanonicalMapping }
        guard !terms.isEmpty else { return folders }

        let whole = trimmed.precomposedStringWithCanonicalMapping
        let baseOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let prefixOptions: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive, .widthInsensitive]

        var ranked: [(index: Int, rank: Int, folder: FolderRef)] = []
        ranked.reserveCapacity(folders.count)
        for (index, folder) in folders.enumerated() {
            let displayPath = folder.displayPath.precomposedStringWithCanonicalMapping
            guard terms.allSatisfy({ displayPath.range(of: $0, options: baseOptions) != nil }) else { continue }
            let name = folder.displayName.precomposedStringWithCanonicalMapping
            let rank: Int
            if name.range(of: whole, options: prefixOptions) != nil {
                rank = 0
            } else if name.range(of: whole, options: baseOptions) != nil {
                rank = 1
            } else {
                rank = 2
            }
            ranked.append((index, rank, folder))
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.index < b.index
        }
        return ranked.map(\.folder)
    }
}
