import Foundation
import Testing
@testable import SpindleCore

private func folder(_ name: String) -> FolderRef {
    FolderRef(vaultPath: "/tmp/Vault", relativePath: name)
}

@Suite("FolderChoice")
struct FolderChoiceTests {
    @Test func selectBecomesDefaultWhenNoDefaultYet() {
        let a = folder("A")
        var choice = FolderChoice()
        #expect(choice.current == nil)

        choice.select(a)
        #expect(choice.defaultFolder == a)
        #expect(choice.oneTimeFolder == nil)
        #expect(choice.current == a)
    }

    @Test func selectBecomesOneTimeWhenDefaultExists() {
        let a = folder("A")
        let b = folder("B")
        var choice = FolderChoice(defaultFolder: a)

        choice.select(b)
        #expect(choice.defaultFolder == a)
        #expect(choice.oneTimeFolder == b)
        #expect(choice.current == b)

        // Choosing the default again clears the one-time folder.
        choice.select(a)
        #expect(choice.oneTimeFolder == nil)
        #expect(choice.current == a)
    }

    @Test func makeCurrentDefaultPromotesOneTime() {
        let a = folder("A")
        let b = folder("B")
        var choice = FolderChoice(defaultFolder: a)
        choice.select(b)
        choice.makeCurrentDefault()
        #expect(choice.defaultFolder == b)
        #expect(choice.oneTimeFolder == nil)
        #expect(choice.current == b)

        // With no one-time folder it is a no-op.
        choice.makeCurrentDefault()
        #expect(choice.defaultFolder == b)
    }

    @Test func noteSavedClearsOneTime() {
        let a = folder("A")
        let b = folder("B")
        var choice = FolderChoice(defaultFolder: a)
        choice.select(b)
        choice.noteSaved()
        #expect(choice.oneTimeFolder == nil)
        #expect(choice.current == a)
    }

    @Test func setDefaultChangesDefaultAndClearsMatchingOneTime() {
        let a = folder("A")
        let b = folder("B")
        let c = folder("C")
        var choice = FolderChoice(defaultFolder: a)
        choice.select(c)
        choice.setDefault(b)
        #expect(choice.defaultFolder == b)
        #expect(choice.oneTimeFolder == c)
        #expect(choice.current == c)

        choice.setDefault(c)
        #expect(choice.defaultFolder == c)
        #expect(choice.oneTimeFolder == nil)
        #expect(choice.current == c)
    }

    @Test func favoritesLimitAndToggle() {
        let folders = (1...10).map { folder("F\($0)") }
        var choice = FolderChoice()
        #expect(FolderChoice.maxFavorites == 9)

        for f in folders.prefix(9) {
            choice.toggleFavorite(f)
        }
        #expect(choice.favorites.count == 9)
        #expect(choice.isFavorite(folders[0]))
        #expect(!choice.isFavorite(folders[9]))

        // Adding when full does nothing.
        choice.toggleFavorite(folders[9])
        #expect(choice.favorites.count == 9)
        #expect(!choice.isFavorite(folders[9]))

        // Removing then adding works again.
        choice.toggleFavorite(folders[4])
        #expect(choice.favorites.count == 8)
        #expect(!choice.isFavorite(folders[4]))
        choice.toggleFavorite(folders[9])
        #expect(choice.favorites.count == 9)
        #expect(choice.favorites.last == folders[9])
    }

    @Test func moveFavoriteReordersAndIgnoresInvalidIndexes() {
        let a = folder("A")
        let b = folder("B")
        let c = folder("C")
        let d = folder("D")
        var choice = FolderChoice(favorites: [a, b, c, d])

        choice.moveFavorite(from: 0, to: 3)
        #expect(choice.favorites == [b, c, d, a])

        choice.moveFavorite(from: 3, to: 1)
        #expect(choice.favorites == [b, a, c, d])

        let before = choice.favorites
        choice.moveFavorite(from: -1, to: 1)
        choice.moveFavorite(from: 0, to: 4)
        choice.moveFavorite(from: 4, to: 0)
        choice.moveFavorite(from: 2, to: 2)
        #expect(choice.favorites == before)
    }

    @Test func oneTimeFolderIsNotEncoded() throws {
        let a = folder("A")
        let b = folder("B")
        var choice = FolderChoice(favorites: [a], defaultFolder: a)
        choice.select(b)
        #expect(choice.oneTimeFolder == b)

        let data = try JSONEncoder().encode(choice)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(Set(object?.keys.map { $0 } ?? []) == ["favorites", "defaultFolder"])

        let decoded = try JSONDecoder().decode(FolderChoice.self, from: data)
        #expect(decoded.favorites == [a])
        #expect(decoded.defaultFolder == a)
        #expect(decoded.oneTimeFolder == nil)
        #expect(decoded.current == a)

        let empty = FolderChoice()
        let emptyData = try JSONEncoder().encode(empty)
        let emptyDecoded = try JSONDecoder().decode(FolderChoice.self, from: emptyData)
        #expect(emptyDecoded == empty)
    }
}
