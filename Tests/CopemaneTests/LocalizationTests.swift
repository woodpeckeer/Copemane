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

  @Test(arguments: [
    ("import.done", "Items imported: 1"),
    ("import.exists", "Already here, not imported: 1"),
    ("restore.missingImages", "Images not restored: 1 (backup file missing or damaged)"),
    ("status.historyLimit", "The history limit is 1. Select fewer items"),
  ])
  func englishCountMessagesReadCorrectlyForOne(key: String, expected: String) throws {
    #expect(String(format: try #require(try table("en")[key]), 1) == expected)
  }

  @Test(arguments: [
    ("import.done", "1件を読み込みました"),
    ("import.exists", "1件は、すでにあるため読み込みませんでした"),
    ("restore.missingImages", "1件の画像は、バックアップのファイルがないか壊れているため復元できませんでした"),
    ("status.historyLimit", "履歴に残せるのは1件までです。選択する項目を減らしてください"),
  ])
  func japaneseCountMessagesStayTheSame(key: String, expected: String) throws {
    #expect(String(format: try #require(try table("ja")[key]), 1) == expected)
  }

  /// 2 つ目の文は、今のデータが残るときだけ続けて出す。
  @Test(arguments: [
    (
      "ja",
      "登録した項目とグループが、バックアップの内容に置き換わります。バックアップ後の変更は失われます。履歴は残ります。現在のデータは「前回の復元前のデータ」として残ります。",
      "現在のデータは"
    ),
    (
      "en",
      "Saved items and groups will be replaced with the backup. Later changes will be lost. History is kept. Your current data stays available as “Data before the last restore”",
      "Your current data"
    ),
  ])
  func restoreConfirmationIsSplitBeforeTheSentenceAboutTheCurrentData(language: String, full: String, opening: String) throws {
    let strings = try table(language)
    let base = try #require(strings["restore.detail"])
    let kept = try #require(strings["restore.detail.kept"])
    #expect(!base.contains(opening))
    #expect(kept.contains(opening))
    #expect(full.hasPrefix(base))
    #expect(full.hasSuffix(kept))
    #expect(["", " ", ". "].contains(String(full.dropFirst(base.count).dropLast(kept.count))))
  }

  @Test func unknownKeyIsReturnedAsIs() {
    #expect(L10n.text("no.such.key") == "no.such.key")
  }

  @Test func argumentsAreFilledIn() {
    #expect(L10n.text("import.done", 3).contains("3"))
  }
}
