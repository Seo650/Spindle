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

private func makeFolder(_ url: URL) throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
}

private func ref(relativePath: String = "") -> FolderRef {
    FolderRef(vaultPath: "/tmp/Vault", relativePath: relativePath)
}

@Suite("Vault")
struct VaultTests {
    @Test func vaultNameIsLastPathComponent() {
        #expect(Vault(path: "/Users/me/Vaults/My Vault").name == "My Vault")
        #expect(Vault(path: "/Users/me/Vaults/My Vault/").name == "My Vault")
    }

    @Test func defaultConfigURLPointsIntoApplicationSupport() {
        let url = VaultLocator.defaultConfigURL
        #expect(url.isFileURL)
        #expect(url.path.hasSuffix("/Library/Application Support/obsidian/obsidian.json"))
        #expect(url.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path))
    }

    @Test func obsidianVaultsOrdering() throws {
        try withTempDir { root in
            let openNew = root.appendingPathComponent("OpenNew")
            let openOld = root.appendingPathComponent("OpenOld")
            let closedNew = root.appendingPathComponent("ClosedNew")
            let closedOld = root.appendingPathComponent("ClosedOld")
            let missing = root.appendingPathComponent("Missing")
            for dir in [openNew, openOld, closedNew, closedOld] {
                try makeFolder(dir)
            }
            let config: [String: Any] = [
                "vaults": [
                    "a": ["path": closedOld.path, "ts": 100, "open": false],
                    "b": ["path": closedNew.path, "ts": 300],
                    "c": ["path": openOld.path, "ts": 200, "open": true],
                    "d": ["path": openNew.path, "ts": 400, "open": true],
                    "e": ["path": missing.path, "ts": 999, "open": true],
                    "f": ["ts": 500, "open": true],
                    "g": ["path": "", "open": true],
                ]
            ]
            let configURL = root.appendingPathComponent("obsidian.json")
            let data = try JSONSerialization.data(withJSONObject: config)
            try data.write(to: configURL)

            let vaults = VaultLocator.vaults(configURL: configURL)
            #expect(vaults == [
                Vault(path: openNew.path),
                Vault(path: openOld.path),
                Vault(path: closedNew.path),
                Vault(path: closedOld.path),
            ])
        }
    }

    @Test func obsidianVaultsTiesOnTimestampSortByPath() throws {
        try withTempDir { root in
            let a = root.appendingPathComponent("A")
            let b = root.appendingPathComponent("B")
            let c = root.appendingPathComponent("C")
            for dir in [a, b, c] { try makeFolder(dir) }
            let config: [String: Any] = [
                "vaults": [
                    "1": ["path": c.path, "ts": 500],
                    "2": ["path": a.path, "ts": 500],
                    "3": ["path": b.path, "ts": 500],
                ]
            ]
            let configURL = root.appendingPathComponent("obsidian.json")
            try JSONSerialization.data(withJSONObject: config).write(to: configURL)
            let vaults = VaultLocator.vaults(configURL: configURL)
            #expect(vaults == [Vault(path: a.path), Vault(path: b.path), Vault(path: c.path)])
        }
    }

    @Test func obsidianVaultsBrokenOrMissingConfigIsEmpty() throws {
        try withTempDir { root in
            let missingURL = root.appendingPathComponent("nope.json")
            #expect(VaultLocator.vaults(configURL: missingURL) == [])

            let brokenURL = root.appendingPathComponent("broken.json")
            try Data("{not json".utf8).write(to: brokenURL)
            #expect(VaultLocator.vaults(configURL: brokenURL) == [])

            let wrongShapeURL = root.appendingPathComponent("shape.json")
            try Data("{\"vaults\":[1,2]}".utf8).write(to: wrongShapeURL)
            #expect(VaultLocator.vaults(configURL: wrongShapeURL) == [])

            let noVaultsURL = root.appendingPathComponent("empty.json")
            try Data("{}".utf8).write(to: noVaultsURL)
            #expect(VaultLocator.vaults(configURL: noVaultsURL) == [])
        }
    }

    @Test func folderIndexListsFoldersRootFirstSorted() throws {
        try withTempDir { root in
            let vaultDir = root.appendingPathComponent("MyVault")
            let outside = root.appendingPathComponent("Outside")
            for rel in [
                "alpha", "beta", "alpha/inner", "alpha/inner/deep", "Package.app", "Package.app/Contents",
                ".hidden", ".hidden/sub", "alpha/.dot", ".obsidian",
            ] {
                try makeFolder(vaultDir.appendingPathComponent(rel))
            }
            try makeFolder(outside)
            try FileManager.default.createSymbolicLink(
                at: vaultDir.appendingPathComponent("linked"),
                withDestinationURL: outside
            )

            let vault = Vault(path: vaultDir.path)
            let folders = FolderIndex.folders(in: vault)
            #expect(folders.map(\.relativePath) == [
                "", "alpha", "alpha/inner", "alpha/inner/deep", "beta", "Package.app", "Package.app/Contents",
            ])

            let rootRef = folders[0]
            #expect(rootRef.vaultPath == vault.path)
            #expect(rootRef.displayName == "MyVault")
            #expect(rootRef.displayPath == "MyVault")
            #expect(rootRef.url.path == vaultDir.path)

            let inner = folders[3]
            #expect(inner.displayName == "deep")
            #expect(inner.displayPath == "MyVault/alpha/inner/deep")
            #expect(inner.url.path.hasSuffix("/MyVault/alpha/inner/deep"))
            #expect(inner.url.hasDirectoryPath)

            // The order after the root follows localizedStandardCompare.
            let rest = Array(folders.dropFirst().map(\.relativePath))
            let sorted = rest.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            #expect(rest == sorted)

            #expect(FolderIndex.folders(in: vault, limit: 3).map(\.relativePath) == ["", "alpha", "Package.app"])
            // A saved favourite must equal the same folder found by a later scan.
            #expect(folders[2] == FolderRef(vaultPath: vault.path, relativePath: "alpha/inner"))
            #expect(FolderIndex.folders(in: vault, limit: 0).isEmpty)
            #expect(FolderIndex.folders(in: Vault(path: root.appendingPathComponent("nope").path)).isEmpty)
        }
    }

    @Test func folderIndexNormalizesHangulToNFC() throws {
        try withTempDir { root in
            let vaultDir = root.appendingPathComponent("Vault")
            try makeFolder(vaultDir)
            let nfc = "한글".precomposedStringWithCanonicalMapping
            let nfd = "한글".decomposedStringWithCanonicalMapping
            try makeFolder(vaultDir.appendingPathComponent(nfd))

            let folders = FolderIndex.folders(in: Vault(path: vaultDir.path))
            #expect(folders.count == 2)
            let rel = folders[1].relativePath
            #expect(Array(rel.utf8) == Array(nfc.utf8))
            #expect(Array(folders[1].displayName.utf8) == Array(nfc.utf8))
            #expect(Array(folders[1].displayPath.utf8) == Array(("Vault/" + nfc).utf8))
        }
    }

    @Test func filterEmptyQueryReturnsInputUnchanged() {
        let input = [ref(relativePath: "b"), ref(relativePath: "a")]
        #expect(FolderIndex.filter(input, query: "") == input)
        #expect(FolderIndex.filter(input, query: "   \n") == input)
    }

    @Test func filterKoreanAndMixedCase() throws {
        try withTempDir { root in
            let vaultDir = root.appendingPathComponent("Vault")
            for rel in ["노트/한글", "노트/한글 메모", "Work/한글", "Work/Project A", "Other/Project B"] {
                try makeFolder(vaultDir.appendingPathComponent(rel))
            }
            let folders = FolderIndex.folders(in: Vault(path: vaultDir.path))

            let korean = FolderIndex.filter(folders, query: "한글")
            #expect(korean.map(\.relativePath) == ["노트/한글", "노트/한글 메모", "Work/한글"])

            let twoTerms = FolderIndex.filter(folders, query: "노트 한글")
            #expect(twoTerms.map(\.relativePath) == ["노트/한글", "노트/한글 메모"])

            let mixedCase = FolderIndex.filter(folders, query: "wOrK")
            #expect(mixedCase.map(\.relativePath) == ["Work", "Work/한글", "Work/Project A"])

            let project = FolderIndex.filter(folders, query: "wOrK PROJECT")
            #expect(project.map(\.relativePath) == ["Work/Project A"])

            let noMatch = FolderIndex.filter(folders, query: "없는폴더")
            #expect(noMatch.isEmpty)
        }
    }

    @Test func filterRankingIsStable() {
        let input = [
            ref(relativePath: "my-alpha"),
            ref(relativePath: "alpha-dir/file"),
            ref(relativePath: "alpha"),
            ref(relativePath: "alpha-two"),
            ref(relativePath: "beta-alpha"),
        ]
        let result = FolderIndex.filter(input, query: "alpha")
        #expect(result.map(\.relativePath) == ["alpha", "alpha-two", "my-alpha", "beta-alpha", "alpha-dir/file"])
    }

    @Test func filterIsDiacriticAndWidthInsensitive() {
        let input = [
            ref(relativePath: "Café"),
            ref(relativePath: "Ｆｕｌｌ"),
            ref(relativePath: "Other"),
        ]
        #expect(FolderIndex.filter(input, query: "cafe").map(\.relativePath) == ["Café"])
        #expect(FolderIndex.filter(input, query: "full").map(\.relativePath) == ["Ｆｕｌｌ"])
        #expect(FolderIndex.filter(input, query: "THER").map(\.relativePath) == ["Other"])
    }
}
