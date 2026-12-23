import Foundation
import Testing
@testable import SpindleCore

private func withTempDir(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("SpindleCoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root)
}

@Suite("RecentNotes")
struct RecentNotesTests {
    @Test func touchAddsAndMovesToFrontWithoutDuplicates() {
        let a = URL(fileURLWithPath: "/tmp/notes/A.md")
        let b = URL(fileURLWithPath: "/tmp/notes/B.md")
        let c = URL(fileURLWithPath: "/tmp/notes/C.md")
        var recent = RecentNotes()

        recent.touch(a)
        recent.touch(b)
        recent.touch(c)
        #expect(recent.notes.map(\.path) == [c.path, b.path, a.path])
        #expect(recent.notes.map(\.title) == ["C", "B", "A"])
        #expect(recent.notes.map(\.url) == [c, b, a])

        recent.touch(a)
        #expect(recent.notes.map(\.path) == [a.path, c.path, b.path])
        #expect(recent.notes.count == 3)
    }

    @Test func touchKeepsAtMostLimit() {
        var recent = RecentNotes()
        let urls = (1...8).map { URL(fileURLWithPath: "/tmp/notes/Note \($0).md") }
        for url in urls {
            recent.touch(url)
        }
        #expect(RecentNotes.limit == 5)
        #expect(recent.notes.count == 5)
        #expect(recent.notes.map(\.title) == ["Note 8", "Note 7", "Note 6", "Note 5", "Note 4"])
    }

    @Test func touchComparesNFCPaths() {
        let nfcPath = "/tmp/notes/한글 노트.md".precomposedStringWithCanonicalMapping
        let nfdPath = nfcPath.decomposedStringWithCanonicalMapping
        #expect(Array(nfcPath.utf8) != Array(nfdPath.utf8))

        var recent = RecentNotes(notes: [
            RecentNote(path: nfdPath, title: "한글 노트", url: URL(fileURLWithPath: nfdPath)),
            RecentNote(path: "/tmp/notes/other.md", title: "other", url: URL(fileURLWithPath: "/tmp/notes/other.md")),
        ])
        recent.touch(URL(fileURLWithPath: nfcPath))

        #expect(recent.notes.count == 2)
        #expect(Array(recent.notes[0].path.utf8) == Array(nfcPath.utf8))
        #expect(recent.notes[1].path == "/tmp/notes/other.md")
    }

    @Test func touchTitleStripsMarkdownExtension() {
        var recent = RecentNotes()
        recent.touch(URL(fileURLWithPath: "/tmp/notes/My Note.md"))
        recent.touch(URL(fileURLWithPath: "/tmp/notes/No Extension"))
        #expect(recent.notes.map(\.title) == ["No Extension", "My Note"])
    }

    @Test func existingFiltersMissingFilesAndKeepsOrder() throws {
        try withTempDir { root in
            let first = root.appendingPathComponent("first.md")
            let second = root.appendingPathComponent("second.md")
            let gone = root.appendingPathComponent("gone.md")
            try Data("a".utf8).write(to: first)
            try Data("b".utf8).write(to: second)

            var recent = RecentNotes()
            recent.touch(first)
            recent.touch(second)
            recent.touch(gone)

            #expect(recent.existing().map(\.path) == [second.path, first.path])
            #expect(recent.notes.count == 3)

            try FileManager.default.removeItem(at: second)
            #expect(recent.existing().map(\.path) == [first.path])
        }
    }

    @Test func codableRoundTrip() throws {
        var recent = RecentNotes()
        recent.touch(URL(fileURLWithPath: "/tmp/notes/One.md"))
        recent.touch(URL(fileURLWithPath: "/tmp/notes/Two.md"))
        let data = try JSONEncoder().encode(recent)
        let decoded = try JSONDecoder().decode(RecentNotes.self, from: data)
        #expect(decoded == recent)
    }
}
