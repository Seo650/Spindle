import Foundation
import Testing
@testable import SpindleCore

@Suite("Folder creation and links")
struct FolderCreationTests {
    private let existing = [FolderRef(vaultPath: "/V", relativePath: ""), FolderRef(vaultPath: "/V", relativePath: "Inbox")]
    private func new(_ path: String) -> String? { FolderIndex.newFolder(path: path, inVault: "/V", existing: existing)?.relativePath }

    @Test func proposesOnlyUsableNewFolders() {
        #expect(new("수업/과제") == "수업/과제")
        #expect(new(" /수업 / 과제/ ") == "수업/과제")
        #expect(new("과제".decomposedStringWithCanonicalMapping).map { Array($0.utf8) } == Array("과제".utf8))
        for bad in ["", "  ", "/", "inbox", "../밖", "a/../b", ".hidden", "a:b", "a#b", "[x]", "끝."] { #expect(new(bad) == nil, "\(bad)") }
        #expect(FolderIndex.newFolder(path: "Inbox", inVault: "/Other", existing: existing) != nil)
    }

    @Test func createsNestedFoldersWithComposedNames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { _ = chmod(root.path, 0o755); try? FileManager.default.removeItem(at: root) }
        let folder = FolderRef(vaultPath: root.path, relativePath: "수업/과제")
        try NoteStore().createFolder(folder)
        try NoteStore().createFolder(folder)
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: root.path).first)
        #expect(Array(name.utf8) == Array("수업".utf8))
        #expect(FolderIndex.folders(in: Vault(path: root.path)).contains(folder))

        try Data().write(to: root.appendingPathComponent("file"))
        #expect(throws: NoteStoreError.self) { try NoteStore().createFolder(FolderRef(vaultPath: root.path, relativePath: "file/sub")) }
        #expect(throws: NoteStoreError.folderMissing(root.path + "/none")) {
            try NoteStore().createFolder(FolderRef(vaultPath: root.path + "/none", relativePath: "a"))
        }
        _ = chmod(root.path, 0o555)
        #expect(throws: NoteStoreError.permissionDenied(root.path + "/b")) { try NoteStore().createFolder(FolderRef(vaultPath: root.path, relativePath: "b")) }
    }

    @Test func linksEscapeEverythingSpecial() {
        #expect(ObsidianLink.vault("A&B +1")?.absoluteString == "obsidian://open?vault=A%26B%20%2B1")
        #expect(ObsidianLink.note("/V/가.md")?.absoluteString == "obsidian://open?path=%2FV%2F%EA%B0%80%2Emd")
    }
}
