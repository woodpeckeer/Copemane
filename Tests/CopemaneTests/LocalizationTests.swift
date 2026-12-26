import Foundation
import Testing
@testable import Copemane

private let sources = URL(filePath: #filePath)
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appending(path: "Sources/Copemane")

private func table(_ language: String) throws -> [String: String] {
  let url = sources.appending(path: "Resources/\(language).lproj/Localizable.strings")
  let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
  return try #require(plist as? [String: String])
}

@Suite struct LocalizationTests {
  @Test func bothLanguagesHaveTheSameKeys() throws {
    let ja = try Set(table("ja").keys), en = try Set(table("en").keys)
    #expect(ja.subtracting(en) == [])
    #expect(en.subtracting(ja) == [])
    #expect(!ja.isEmpty)
  }

  @Test(arguments: ["ja", "en"])
  func importPermissionGuideIsTranslated(language: String) throws {
    let keys = try Set(table(language).keys)
    #expect(keys.contains("import.denied.detail"))
    #expect(keys.contains("import.permissionOff"))
  }

  @Test func fixedGroupNames() throws {
    #expect(try table("ja")["scope.all"] == "すべて")
    #expect(try table("en")["scope.all"] == "All")
    #expect(try table("ja")["scope.ungrouped"] == "グループなし")
    #expect(try table("en")["scope.ungrouped"] == "No Group")
    #expect(try table("ja")["scope.history"] == "履歴")
    #expect(try table("en")["scope.history"] == "History")
  }

  @Test func everyKeyUsedInCodeIsTranslated() throws {
    let keys = try Set(table("ja").keys)
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    for case let url as URL in files where url.pathExtension == "swift" {
      let code = try String(contentsOf: url, encoding: .utf8)
      for match in code.matches(of: /L10n\.text\("([^"\\]+)"/) {
        #expect(keys.contains(String(match.1)), "\(url.lastPathComponent)")
      }
    }
  }

  @Test func unknownKeyIsReturnedAsIs() {
    #expect(L10n.text("no.such.key") == "no.such.key")
  }

  @Test func argumentsAreFilledIn() {
    #expect(L10n.text("import.done", 3).contains("3"))
  }
}
