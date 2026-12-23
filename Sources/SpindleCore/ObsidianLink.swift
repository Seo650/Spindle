import Foundation

/// Links that Obsidian itself handles (obsidian://).
public enum ObsidianLink {
    public static func vault(_ name: String) -> URL? { link("vault", name) }
    public static func note(_ path: String) -> URL? { link("path", path) }

    private static func link(_ key: String, _ value: String) -> URL? {
        // Letters and digits only: "&", "+", "#" and "/" in a name must not be read as part of the link.
        var allowed = CharacterSet(charactersIn: "a"..."z")
        allowed.insert(charactersIn: "A"..."Z")
        allowed.insert(charactersIn: "0"..."9")
        return value.precomposedStringWithCanonicalMapping.addingPercentEncoding(withAllowedCharacters: allowed)
            .flatMap { URL(string: "obsidian://open?\(key)=\($0)") }
    }
}
