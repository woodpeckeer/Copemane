import Foundation
import Testing
@testable import HikidashiCore

private let unregistered = ItemGroup.unregisteredID
private let ungrouped = ItemGroup.ungroupedID

@Suite struct ListingTests {
  let store: Store
  init() throws { store = try Store.inMemory() }

  private func names(_ scope: ListScope, _ query: String = "") throws -> [String] {
    try store.rows(in: scope, query: query).map(\.name)
  }

  @Test func allExcludesHistory() throws {
    let saved = try store.addItem(name: "登録", body: "a", to: ungrouped)
    let copied = try store.addItem(name: "", body: "b", to: unregistered)
    #expect(try store.rows(in: .all, query: "").map(\.id) == [saved.id])
    #expect(try store.rows(in: .history, query: "").map(\.id) == [copied.id])
  }

  @Test func allUsesGroupOrderThenItemOrder() throws {
    let a = try store.addGroup(name: "a", icon: "tray"), b = try store.addGroup(name: "b", icon: "tray")
    try store.reorderGroup(b.id, before: a.id)
    for (name, group) in [("なし", ungrouped), ("a1", a.id), ("b1", b.id), ("a2", a.id), ("b2", b.id)] {
      _ = try store.addItem(name: name, body: "x\(name)", to: group)
    }
    #expect(try names(.all) == ["b1", "b2", "a1", "a2", "なし"])
  }

  @Test func allSortsInsideEachGroup() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    for (name, group) in [("b", mail.id), ("a", ungrouped), ("c", mail.id), ("0", ungrouped)] { _ = try store.addItem(name: name, body: name, to: group) }
    try store.setSortMode(.name, for: .all)
    #expect(try names(.all) == ["b", "c", "0", "a"])
    try store.countUse([try #require(try store.rows(in: .all, query: "c").first).id])
    try store.setSortMode(.mostUsed, for: .all)
    #expect(try names(.all) == ["c", "b", "a", "0"])
  }

  @Test func nameSortFollowsFinder() throws {
    for name in ["b2", "B10", "a"] { _ = try store.addItem(name: name, body: name, to: ungrouped) }
    try store.setSortMode(.name, for: .group(ungrouped))
    #expect(try names(.group(ungrouped)) == ["a", "b2", "B10"])
  }

  @Test func unnamedItemSortsByBody() throws {
    _ = try store.addItem(name: "c", body: "1", to: ungrouped)
    _ = try store.addItem(name: "", body: "b の中身", to: ungrouped)
    _ = try store.addItem(name: "a", body: "9", to: ungrouped)
    try store.setSortMode(.name, for: .group(ungrouped))
    #expect(try names(.group(ungrouped)) == ["a", "b の中身", "c"])
  }

  @Test func mostUsedSort() throws {
    let ids = try ["a", "b", "c"].map { try store.addItem(name: $0, body: $0, to: ungrouped).id }
    try store.countUse([ids[2]]); try store.countUse([ids[2]]); try store.countUse([ids[1]])
    try store.setSortMode(.mostUsed, for: .group(ungrouped))
    #expect(try names(.group(ungrouped)) == ["c", "b", "a"])
  }

  @Test func historyIsNewestFirst() throws {
    for (body, time) in [("古い", 1.0), ("新しい", 3.0), ("中間", 2.0)] {
      _ = try store.addItem(name: "", body: body, to: unregistered, now: Date(timeIntervalSince1970: time))
    }
    try store.setSortMode(.name, for: .history)
    #expect(try store.rows(in: .history, query: "").map(\.preview) == ["新しい", "中間", "古い"])
  }

  @Test(arguments: [("ＡＢＣ", "abc"), ("ｶﾅ", "カナ"), ("Tail", "TAIL"), ("ガス", "ｶﾞｽ")])
  func searchIgnoresCaseAndWidth(body: String, query: String) throws {
    _ = try store.addItem(name: "", body: body, to: ungrouped)
    #expect(try store.rows(in: .all, query: query).count == 1)
  }

  @Test func searchStaysInScope() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    _ = try store.addItem(name: "同じ語", body: "a", to: mail.id)
    _ = try store.addItem(name: "同じ語", body: "b", to: ungrouped)
    #expect(try store.rows(in: .group(mail.id), query: "同じ").count == 1)
    #expect(try store.rows(in: .all, query: "同じ").count == 2)
    #expect(try store.rows(in: .history, query: "同じ").isEmpty)
  }

  @Test func searchTreatsSymbolsLiterally() throws {
    _ = try store.addItem(name: "", body: "進捗 100%", to: ungrouped)
    _ = try store.addItem(name: "", body: "進捗 1000", to: ungrouped)
    #expect(try store.rows(in: .all, query: "100%").count == 1)
  }

  @Test func searchFindsTextBeyondPreview() throws {
    _ = try store.addItem(name: "", body: String(repeating: "あ", count: 501) + "目印", to: ungrouped)
    let rows = try store.rows(in: .all, query: "目印")
    #expect(rows.count == 1)
    #expect(rows.first?.preview.count == 500)
  }

  @Test func listingIsFast() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(path: folder.appending(path: "a.sqlite").path)
    _ = try store.addItem(name: "大きい", body: String(repeating: "長い文字 abc\n", count: 280_000), to: ungrouped)
    for i in 1..<500 { _ = try store.addItem(name: "項目 \(i)", body: "中身 \(i)", to: ungrouped) }
    for i in 0..<200 { _ = try store.addItem(name: "", body: "履歴 \(i)", to: unregistered) }
    try store.setSortMode(.name, for: .all)
    for query in ["", "中身 49", "見つからない語"] {
      let best = try (0..<5).map { _ in try ContinuousClock().measure { _ = try store.rows(in: .all, query: query) } }.min()!
      #expect(best < .milliseconds(50), "検索語「\(query)」: \(best)")
    }
  }
}
