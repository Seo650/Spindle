import Foundation

public struct RecentNote: Codable, Hashable, Sendable {
    public var path: String
    /// File name without ".md".
    public var title: String
    public var url: URL

    public init(path: String, title: String, url: URL) {
        self.path = path
        self.title = title
        self.url = url
    }
}

public struct RecentNotes: Codable, Equatable, Sendable {
    public static let limit = 5
    public var notes: [RecentNote]

    public init(notes: [RecentNote] = []) {
        self.notes = notes
    }

    /// Moves `url` to the front (or inserts it), comparing NFC paths; keeps at most `limit`.
    public mutating func touch(_ url: URL) {
        let nfcPath = url.path.precomposedStringWithCanonicalMapping
        notes.removeAll { $0.path.precomposedStringWithCanonicalMapping == nfcPath }

        let name = (nfcPath as NSString).lastPathComponent
        let title = name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
        notes.insert(RecentNote(path: nfcPath, title: title, url: url), at: 0)
        if notes.count > Self.limit {
            notes.removeLast(notes.count - Self.limit)
        }
    }

    /// Only notes whose files still exist, in order.
    public func existing() -> [RecentNote] {
        notes.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
