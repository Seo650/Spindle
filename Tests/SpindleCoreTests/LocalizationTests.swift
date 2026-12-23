import Foundation
import Testing

@Suite("Localization")
struct LocalizationTests {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    private func table(_ language: String, _ name: String) throws -> [String: String] {
        let url = Self.resources.appendingPathComponent("\(language).lproj/\(name).strings")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(plist as? [String: String])
    }

    @Test(arguments: ["ko", "ja", "zh-Hans", "es"])
    func everyLanguageHasTheSameKeysAndPlaceholders(_ language: String) throws {
        for name in ["Localizable", "InfoPlist"] {
            let english = try table("en", name), other = try table(language, name)
            #expect(Set(english.keys) == Set(other.keys))
            for (key, text) in english {
                let translated = other[key] ?? ""
                #expect(!translated.isEmpty, "\(key)")
                #expect(text.components(separatedBy: "%@").count == translated.components(separatedBy: "%@").count, "\(key)")
            }
        }
    }
}
