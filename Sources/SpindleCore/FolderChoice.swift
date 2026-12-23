import Foundation

/// Favourites (max 9, order kept), default folder, and the folder for the note being written.
public struct FolderChoice: Codable, Equatable, Sendable {
    public static let maxFavorites = 9

    public private(set) var favorites: [FolderRef]
    public private(set) var defaultFolder: FolderRef?
    /// Not encoded.
    public private(set) var oneTimeFolder: FolderRef?

    private enum CodingKeys: String, CodingKey {
        case favorites
        case defaultFolder
    }

    public init(favorites: [FolderRef] = [], defaultFolder: FolderRef? = nil, oneTimeFolder: FolderRef? = nil) {
        self.favorites = favorites
        self.defaultFolder = defaultFolder
        self.oneTimeFolder = oneTimeFolder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favorites = try container.decodeIfPresent([FolderRef].self, forKey: .favorites) ?? []
        defaultFolder = try container.decodeIfPresent(FolderRef.self, forKey: .defaultFolder)
        oneTimeFolder = nil
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(favorites, forKey: .favorites)
        try container.encodeIfPresent(defaultFolder, forKey: .defaultFolder)
    }

    public var current: FolderRef? { oneTimeFolder ?? defaultFolder }

    /// Becomes the default when there is no default yet; otherwise one-time.
    /// Choosing the default clears the one-time folder.
    public mutating func select(_ folder: FolderRef) {
        guard let existingDefault = defaultFolder else {
            defaultFolder = folder
            oneTimeFolder = nil
            return
        }
        oneTimeFolder = folder == existingDefault ? nil : folder
    }

    public mutating func makeCurrentDefault() {
        guard let oneTime = oneTimeFolder else { return }
        defaultFolder = oneTime
        oneTimeFolder = nil
    }

    public mutating func setDefault(_ folder: FolderRef) {
        defaultFolder = folder
        if oneTimeFolder == folder {
            oneTimeFolder = nil
        }
    }

    /// Adding when full does nothing; toggling an existing favourite removes it.
    public mutating func toggleFavorite(_ folder: FolderRef) {
        if let index = favorites.firstIndex(of: folder) {
            favorites.remove(at: index)
        } else if favorites.count < Self.maxFavorites {
            favorites.append(folder)
        }
    }

    /// `to` is the final index. Out-of-range indexes are ignored.
    public mutating func moveFavorite(from: Int, to: Int) {
        guard favorites.indices.contains(from), favorites.indices.contains(to), from != to else { return }
        let item = favorites.remove(at: from)
        favorites.insert(item, at: to)
    }

    public func isFavorite(_ folder: FolderRef) -> Bool {
        favorites.contains(folder)
    }

    public mutating func noteSaved() {
        oneTimeFolder = nil
    }
}
