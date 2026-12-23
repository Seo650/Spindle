import Foundation
import Testing
@testable import SpindleCore

private let tokyoCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    if let tz = TimeZone(identifier: "Asia/Tokyo") {
        calendar.timeZone = tz
    }
    return calendar
}()

private let fixedNow: Date = tokyoCalendar.date(
    from: DateComponents(year: 2026, month: 12, day: 23, hour: 14, minute: 5, second: 0)
) ?? Date(timeIntervalSince1970: 0)

private func withTempDir(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("SpindleCoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
        // Make sure read-only fixtures can be removed.
        if let enumerator = FileManager.default.enumerator(atPath: root.path) {
            for case let path as String in enumerator {
                _ = chmod(root.appendingPathComponent(path).path, 0o755)
            }
        }
        _ = chmod(root.path, 0o755)
        try? FileManager.default.removeItem(at: root)
    }
    try body(root)
}

private func folderRef(_ url: URL) -> FolderRef {
    FolderRef(vaultPath: url.path, relativePath: "")
}

private func readText(_ url: URL) throws -> String {
    let data = try Data(contentsOf: url)
    return String(decoding: data, as: UTF8.self)
}

private func writeText(_ text: String, to url: URL) throws {
    try Data(text.utf8).write(to: url)
}

/// Raw file name bytes as readdir returns them.
private func rawDirectoryEntries(_ path: String) -> [[UInt8]] {
    guard let dir = opendir(path) else { return [] }
    defer { closedir(dir) }
    var names: [[UInt8]] = []
    while let entry = readdir(dir) {
        let length = Int(entry.pointee.d_namlen)
        var raw: [UInt8] = []
        withUnsafePointer(to: &entry.pointee.d_name) { pointer in
            pointer.withMemoryRebound(to: UInt8.self, capacity: max(length, 1)) { bytes in
                raw = Array(UnsafeBufferPointer(start: bytes, count: length))
            }
        }
        let name = String(decoding: raw, as: UTF8.self)
        if name == "." || name == ".." { continue }
        names.append(raw)
    }
    return names
}

private func expectStoreError(
    _ matches: (NoteStoreError) -> Bool,
    _ body: () throws -> Void,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    do {
        try body()
        Issue.record("expected an error, but the call succeeded", sourceLocation: sourceLocation)
    } catch let error as NoteStoreError {
        #expect(matches(error), "unexpected error: \(error)", sourceLocation: sourceLocation)
    } catch {
        Issue.record("unexpected error type: \(error)", sourceLocation: sourceLocation)
    }
}

@Suite("NoteStore")
struct NoteStoreTests {
    @Test func createWritesNoteAndReturnsURL() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = NoteStore()

            let url = try store.create(text: "Hello world", in: folderRef(folder), addDate: true, now: fixedNow, calendar: tokyoCalendar)
            #expect(url.lastPathComponent == "Hello world.md")
            #expect(Array(url.path.utf8) == Array((folder.path + "/Hello world.md").precomposedStringWithCanonicalMapping.utf8))
            #expect(try readText(url) == "---\ndate: 2026-12-23\n---\n\nHello world\n")
        }
    }

    @Test func createProducesNFCHangulFileNamesOnDisk() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = NoteStore()

            let nfdInput = "한글 제목".decomposedStringWithCanonicalMapping
            let url = try store.create(text: nfdInput, in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)

            let expectedName = "한글 제목.md".precomposedStringWithCanonicalMapping
            let nfcBytes = Array(expectedName.utf8)
            let nfdBytes = Array(expectedName.decomposedStringWithCanonicalMapping.utf8)
            #expect(nfcBytes != nfdBytes)
            #expect(Array(url.lastPathComponent.utf8) == nfcBytes)

            let entries = rawDirectoryEntries(folder.path)
            #expect(entries.count == 1)
            #expect(entries[0] == nfcBytes)
            #expect(entries[0] != nfdBytes)
        }
    }

    @Test func createNumbersRepeatedTitlesAndNeverOverwrites() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = NoteStore()

            let first = try store.create(text: "Same title", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            let second = try store.create(text: "Same title", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            let third = try store.create(text: "Same title", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)

            #expect(first.lastPathComponent == "Same title.md")
            #expect(second.lastPathComponent == "Same title 2.md")
            #expect(third.lastPathComponent == "Same title 3.md")
            #expect(try readText(first) == "Same title\n")
            #expect(try readText(second) == "Same title\n")
        }
    }

    @Test func createNumbersWhenTitleDiffersOnlyByCase() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = NoteStore()

            let first = try store.create(text: "Hello World", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            let second = try store.create(text: "hello world", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            let third = try store.create(text: "HELLO WORLD", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)

            #expect(first.lastPathComponent == "Hello World.md")
            #expect(second.lastPathComponent == "hello world 2.md")
            #expect(third.lastPathComponent == "HELLO WORLD 3.md")
            #expect(try readText(first) == "Hello World\n")
            let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
            #expect(names.count == 3)
        }
    }

    @Test func createNeverOverwritesExistingFile() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let existing = folder.appendingPathComponent("Title.md")
            try writeText("precious existing content", to: existing)
            let store = NoteStore()

            let url = try store.create(text: "Title", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            #expect(url.lastPathComponent == "Title 2.md")
            #expect(try readText(existing) == "precious existing content")
            #expect(try readText(url) == "Title\n")
        }
    }

    @Test func createInMissingFolderThrowsFolderMissing() throws {
        try withTempDir { root in
            let store = NoteStore()
            let missing = root.appendingPathComponent("NoSuchFolder")
            expectStoreError({ $0 == .folderMissing(missing.path) }) {
                _ = try store.create(text: "Hi", in: folderRef(missing), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(!FileManager.default.fileExists(atPath: missing.path))

            let fileURL = root.appendingPathComponent("plain.txt")
            try writeText("x", to: fileURL)
            expectStoreError({ $0 == .folderMissing(fileURL.path) }) {
                _ = try store.create(text: "Hi", in: folderRef(fileURL), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            }
        }
    }

    @Test func createInReadOnlyFolderThrowsPermissionDenied() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Locked")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(chmod(folder.path, 0o555) == 0)
            defer { _ = chmod(folder.path, 0o755) }

            let store = NoteStore()
            expectStoreError({ error in
                if case .permissionDenied = error { return true }
                return false
            }) {
                _ = try store.create(text: "Hi", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(names.isEmpty)
        }
    }

    @Test func createRejectsBlankText() throws {
        try withTempDir { root in
            let folder = root.appendingPathComponent("Inbox")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = NoteStore()
            expectStoreError({ $0 == .emptyNote }) {
                _ = try store.create(text: "  \n\t ", in: folderRef(folder), addDate: false, now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        }
    }

    // MARK: Append

    @Test func appendOtherDayAddsHeading() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("---\ndate: 2026-12-22\n---\n\nHello\n", to: file)
            let store = NoteStore()
            try store.append(text: "More text", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "---\ndate: 2026-12-22\n---\n\nHello\n\n### 2026-12-23 내용추가\nMore text\n")
        }
    }

    @Test func appendSameDayOmitsHeading() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("---\ndate: 2026-12-23\n---\n\nHello\n", to: file)
            let store = NoteStore()
            try store.append(text: "More text", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "---\ndate: 2026-12-23\n---\n\nHello\n\nMore text\n")
        }
    }

    @Test func appendWithoutDateAddsHeading() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("Hello\n", to: file)
            let store = NoteStore()
            try store.append(text: "More text", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "Hello\n\n### 2026-12-23 내용추가\nMore text\n")
        }
    }

    @Test func appendWithQuotedFrontMatterDate() throws {
        try withTempDir { root in
            let store = NoteStore()
            let sameDay = root.appendingPathComponent("same.md")
            try writeText("---\ndate: \"2026-12-23\"\n---\n\nHello\n", to: sameDay)
            try store.append(text: "More", to: sameDay, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(sameDay) == "---\ndate: \"2026-12-23\"\n---\n\nHello\n\nMore\n")

            let otherDay = root.appendingPathComponent("other.md")
            try writeText("---\ndate: '2026-12-22'\n---\n\nHello\n", to: otherDay)
            try store.append(text: "More", to: otherDay, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(otherDay) == "---\ndate: '2026-12-22'\n---\n\nHello\n\n### 2026-12-23 내용추가\nMore\n")
        }
    }

    @Test func appendIgnoresDateHeadingInsideCodeFence() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("---\ndate: 2026-12-22\n---\n\n```markdown\n## 2026-12-23\n```\n", to: file)
            let store = NoteStore()
            try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "---\ndate: 2026-12-22\n---\n\n```markdown\n## 2026-12-23\n```\n\n### 2026-12-23 내용추가\nMore\n")
        }
    }

    @Test func appendCRLFFile() throws {
        try withTempDir { root in
            let store = NoteStore()
            let file = root.appendingPathComponent("crlf.md")
            try writeText("Hello\r\n", to: file)
            try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "Hello\r\n\r\n### 2026-12-23 내용추가\r\nMore\r\n")
        }
    }

    @Test func appendCRLFFileSameDay() throws {
        try withTempDir { root in
            let store = NoteStore()
            let file = root.appendingPathComponent("crlf.md")
            try writeText("---\r\ndate: 2026-12-23\r\n---\r\n\r\nHello\r\n\r\n", to: file)
            try store.append(text: "More line1\r\nline2", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "---\r\ndate: 2026-12-23\r\n---\r\n\r\nHello\r\n\r\nMore line1\r\nline2\r\n")
        }
    }

    @Test func appendFileWithoutTrailingNewline() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("Hello", to: file)
            let store = NoteStore()
            try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "Hello\n\n### 2026-12-23 내용추가\nMore\n")
        }
    }

    @Test func appendEmptySuffixOmitsSpace() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("Hello\n", to: file)
            let store = NoteStore()
            try store.append(text: "More", to: file, headingSuffix: "", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "Hello\n\n### 2026-12-23\nMore\n")
        }
    }

    @Test func appendKeepsChangesMadeBetweenAppends() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("First\n", to: file)
            let store = NoteStore()
            try store.append(text: "Second", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "First\n\n### 2026-12-23 내용추가\nSecond\n")

            // Someone edits the file between the two appends.
            let edited = try readText(file) + "\nHand edit\n"
            try writeText(edited, to: file)
            try store.append(text: "Third", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)

            #expect(try readText(file) == "First\n\n### 2026-12-23 내용추가\nSecond\n\nHand edit\n\nThird\n")
        }
    }

    @Test func appendRejectsBlankText() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("note.md")
            try writeText("Hello\n", to: file)
            let store = NoteStore()
            expectStoreError({ $0 == .emptyNote }) {
                try store.append(text: " \n\t", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(try readText(file) == "Hello\n")
        }
    }

    @Test func appendToMissingNoteThrowsNoteMissing() throws {
        try withTempDir { root in
            let missing = root.appendingPathComponent("missing.md")
            let store = NoteStore()
            expectStoreError({ $0 == .noteMissing(missing.path) }) {
                try store.append(text: "More", to: missing, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(!FileManager.default.fileExists(atPath: missing.path))
        }
    }

    @Test func appendToNonUTF8FileThrowsNotUTF8() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("bad.md")
            try Data([0xFF, 0xFE, 0x41, 0x0A]).write(to: file)
            let store = NoteStore()
            expectStoreError({ $0 == .notUTF8(file.path) }) {
                try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(try Data(contentsOf: file) == Data([0xFF, 0xFE, 0x41, 0x0A]))
        }
    }

    @Test func appendToReadOnlyFileThrowsPermissionDenied() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("locked.md")
            try writeText("Hello\n", to: file)
            #expect(chmod(file.path, 0o444) == 0)
            defer { _ = chmod(file.path, 0o644) }
            let store = NoteStore()
            expectStoreError({ error in
                if case .permissionDenied = error { return true }
                return false
            }) {
                try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            }
            #expect(try readText(file) == "Hello\n")
        }
    }

    @Test func appendToEmptyFileStartsWithHeading() throws {
        try withTempDir { root in
            let file = root.appendingPathComponent("empty.md")
            try writeText("", to: file)
            let store = NoteStore()
            try store.append(text: "More", to: file, headingSuffix: "내용추가", now: fixedNow, calendar: tokyoCalendar)
            #expect(try readText(file) == "### 2026-12-23 내용추가\nMore\n")
        }
    }
}
