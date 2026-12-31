import Foundation
import Testing
@testable import CopemaneCore

@Suite final class BackupTests {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  let store: Store
  let backup: Backup
  let day: TimeInterval = 86_400
  let start = Date(timeIntervalSince1970: 1_800_000_000)

  init() throws {
    store = try Store.inMemory()
    backup = Backup(directory: folder)
  }
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func fill(_ store: Store) throws {
    let mail = try store.addGroup(name: "メール", icon: "envelope"), command = try store.addGroup(name: "コマンド", icon: "terminal")
    try store.reorderGroup(command.id, before: mail.id)
    for (name, body, group) in [("一", "1", mail.id), ("二", "2\n改行", mail.id), ("", "3", ItemGroup.ungroupedID)] {
      _ = try store.addItem(name: name, body: body, to: group, now: start)
    }
    try store.reorder(store.rows(in: .group(mail.id), query: "")[1].id, before: store.rows(in: .group(mail.id), query: "")[0].id)
    try store.countUse([store.rows(in: .group(mail.id), query: "")[0].id])
    try store.setSortMode(.name, for: .group(mail.id))
    try store.setSortMode(.mostUsed, for: .all)
  }

  private func summary(_ store: Store) throws -> [String] {
    let groups = try store.groups()
    var lines = groups.map { "\($0.name) \($0.icon)" } + ["all \(try store.sortMode(.all))"]
    for (name, scope) in groups.map({ ($0.name, ListScope.group($0.id)) }) + [("なし", .group(ItemGroup.ungroupedID))] {
      lines.append("\(name) \(try store.sortMode(scope))")
      for row in try store.rows(in: scope, query: "").sorted(by: { $0.position < $1.position }) {
        lines.append("\(row.name)|\(try store.item(row.id)!.body)|\(row.useCount)|\(row.copiedAt.timeIntervalSince1970)")
      }
    }
    return lines
  }

  @Test func backupExcludesHistory() throws {
    try fill(store)
    _ = try store.addItem(name: "", body: "履歴の秘密", to: ItemGroup.unregisteredID)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    #expect(try !String(contentsOf: file, encoding: .utf8).contains("履歴の秘密"))
  }

  @Test func oncePerDay() throws {
    try fill(store)
    #expect(try backup.runIfNeeded(store: store, now: start) != nil)
    #expect(try backup.runIfNeeded(store: store, now: start + 60) == nil)
    #expect(try backup.runIfNeeded(store: store, now: start + day) != nil)
  }

  @Test func keepsSevenFiles() throws {
    try fill(store)
    for i in 0..<9 { _ = try backup.runIfNeeded(store: store, now: start + day * Double(i)) }
    let files = try backup.list(now: start + day * 8)
    let names = files.map(\.lastPathComponent)
    #expect(names.count == 7)
    #expect(names == names.sorted(by: >))
    #expect(names.first == files.max { $0.path < $1.path }?.lastPathComponent)
  }

  @Test func emptyStoreDoesNotReplaceGoodBackups() throws {
    #expect(try backup.runIfNeeded(store: store, now: start) == nil)
    #expect(try backup.list().isEmpty)
  }

  @Test func otherFilesAreLeftAlone() throws {
    try fill(store)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let note = folder.appending(path: "memo.json")
    try Data("x".utf8).write(to: note)
    for i in 0..<9 { _ = try backup.runIfNeeded(store: store, now: start + day * Double(i)) }
    #expect(FileManager.default.fileExists(atPath: note.path))
    #expect(try !backup.list().contains { $0.lastPathComponent == "memo.json" })
  }

  @Test func restoreRoundTrip() throws {
    try fill(store)
    let before = try summary(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    _ = try store.addItem(name: "", body: "残る履歴", to: ItemGroup.unregisteredID)
    _ = try store.addGroup(name: "後から", icon: "tray")
    try store.delete([#require(try store.rows(in: .all, query: "").first).id])
    try backup.restore(file, into: store)
    #expect(try summary(store) == before)
    #expect(try store.rows(in: .history, query: "").map(\.preview) == ["残る履歴"])
  }

  @Test func restoreIntoNewStore() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    let other = try Store.inMemory()
    try backup.restore(file, into: other)
    #expect(try summary(other) == summary(store))
  }

  @Test func unnamedItemsInOlderBackupsGetAName() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "copemane-2026-01-01.json")
    let item = #"{"groupID":\#(ItemGroup.ungroupedID),"name":"","body":"最初の行\n次の行","position":0,"useCount":0,"copiedAt":0}"#
    try Data(#"{"version":1,"groups":[],"items":[\#(item)],"sorts":{}}"#.utf8).write(to: file)
    try backup.restore(file, into: store)
    #expect(try store.rows(in: .all, query: "").map(\.name) == ["最初の行"])
  }

  @Test(arguments: ["{", #"{"version":2,"groups":[],"items":[],"sorts":{}}"#, #"{"version":1,"groups":[],"items":[{"groupID":77,"name":"","body":"x","position":0,"useCount":0,"copiedAt":0}],"sorts":{}}"#])
  func brokenBackupChangesNothing(contents: String) throws {
    try fill(store)
    let before = try summary(store)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "copemane-2026-01-01.json")
    try Data(contents.utf8).write(to: file)
    #expect(throws: (any Error).self) { try backup.restore(file, into: store) }
    #expect(try summary(store) == before)
  }

  @Test func restoringKeepsTheDataBeforeIt() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    _ = try store.addItem(name: "控えの後", body: "後から足した", to: ItemGroup.ungroupedID)
    let before = try summary(store)
    #expect(backup.beforeRestore == nil)
    try backup.restoreKeepingCurrent(file, into: store)
    #expect(try summary(store) != before)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try summary(store) == before)
    #expect(try backup.list().map(\.lastPathComponent) == [file.lastPathComponent])
  }

  @Test func restoringAnotherBackupKeepsTheDataBeforeTheFirstRestore() throws {
    _ = try store.addItem(name: "", body: "1 日目", to: ItemGroup.ungroupedID, now: start)
    let first = try #require(try backup.runIfNeeded(store: store, now: start))
    _ = try store.addItem(name: "", body: "2 日目", to: ItemGroup.ungroupedID, now: start)
    let second = try #require(try backup.runIfNeeded(store: store, now: start + day))
    let latest = try store.addItem(name: "", body: "バックアップの後", to: ItemGroup.ungroupedID, now: start)

    try backup.restoreKeepingCurrent(first, into: store)
    // コピーした回数と、並べ方の設定だけの違いでは、上書きしない。
    try store.countUse(store.rows(in: .all, query: "").map(\.id))
    try store.setSortMode(.name, for: .all)
    #expect(try !backup.keepsCurrentData(of: store))
    try backup.restoreKeepingCurrent(second, into: store)

    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try store.rows(in: .all, query: "").map(\.preview) == ["1 日目", "2 日目", latest.body])
  }

  @Test func dataChangedSinceTheLastRestoreIsKeptEvenAfterItIsBackedUp() throws {
    _ = try store.addItem(name: "", body: "1 日目", to: ItemGroup.ungroupedID, now: start)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    _ = try store.addItem(name: "", body: "最初の復元の前", to: ItemGroup.ungroupedID, now: start)
    try backup.restoreKeepingCurrent(file, into: store)

    _ = try store.addItem(name: "", body: "復元の後", to: ItemGroup.ungroupedID, now: start)
    _ = try #require(try backup.runIfNeeded(store: store, now: start + day))
    try backup.restoreKeepingCurrent(file, into: store)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try store.rows(in: .all, query: "").map(\.preview) == ["1 日目", "復元の後"])
  }

  @Test func dataBroughtBackFromBeforeARestoreIsKept() throws {
    _ = try store.addItem(name: "", body: "1 日目", to: ItemGroup.ungroupedID, now: start)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    _ = try store.addItem(name: "", body: "最初の復元の前", to: ItemGroup.ungroupedID, now: start)
    try backup.restoreKeepingCurrent(file, into: store)
    _ = try store.addItem(name: "", body: "復元の後", to: ItemGroup.ungroupedID, now: start)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)

    try backup.restoreKeepingCurrent(file, into: store)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try store.rows(in: .all, query: "").map(\.preview) == ["1 日目", "最初の復元の前"])
  }

  @Test func changesAfterARestoreAreKept() throws {
    _ = try store.addItem(name: "", body: "1 日目", to: ItemGroup.ungroupedID, now: start)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    try backup.restoreKeepingCurrent(file, into: store)
    _ = try store.addItem(name: "", body: "復元の後", to: ItemGroup.ungroupedID, now: start)
    #expect(try backup.keepsCurrentData(of: store))
    try backup.restoreKeepingCurrent(file, into: store)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try store.rows(in: .all, query: "").map(\.preview) == ["1 日目", "復元の後"])
  }

  @Test func todaysBackupSurvivesBackupsDatedInTheFuture() throws {
    try fill(store)
    for i in 1...8 { _ = try backup.runIfNeeded(store: store, now: start + day * Double(30 + i)) }
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(try backup.list().count == 7)
  }

  @Test func backupsDatedInTheFutureAreListedLast() throws {
    try fill(store)
    // 時差のある地域へ移ると、直前の控えの日付が明日になることがある。
    let files = try [30, -1, 0, 31, 1].map { try #require(try backup.runIfNeeded(store: store, now: start + day * $0)) }
    #expect(try backup.list(now: start).map(\.lastPathComponent) == [4, 2, 1, 3, 0].map { files[$0].lastPathComponent })
  }

  @Test func restoringKeepsGroupsWithoutItems() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    let other = try Store.inMemory()
    _ = try other.addGroup(name: "空のグループ", icon: "tray")
    try backup.restoreKeepingCurrent(file, into: other)
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: other)
    #expect(try other.groups().map(\.name) == ["空のグループ"])
  }

  @Test func emptyGroupsDoNotReplaceEarlierItems() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    try backup.restoreKeepingCurrent(file, into: store)
    let earlier = try Data(contentsOf: #require(backup.beforeRestore))
    let other = try Store.inMemory()
    _ = try other.addGroup(name: "空のグループ", icon: "tray")
    try backup.restoreKeepingCurrent(file, into: other)
    #expect(try Data(contentsOf: #require(backup.beforeRestore)) == earlier)
  }

  @Test func restoringIntoEmptyDataKeepsTheEarlierFile() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    try backup.restoreKeepingCurrent(file, into: store)
    let earlier = try Data(contentsOf: #require(backup.beforeRestore))
    try backup.restoreKeepingCurrent(file, into: Store.inMemory())
    #expect(try Data(contentsOf: #require(backup.beforeRestore)) == earlier)
  }

  enum CurrentData: CaseIterable {
    case items, groupsAfterEarlierItems, groupsWithoutEarlierData, groupsAfterEarlierGroups, groupsAfterBrokenEarlierData, nothing

    var isKept: Bool { self != .groupsAfterEarlierItems && self != .nothing }
  }

  @Test(arguments: CurrentData.allCases)
  func currentDataIsKeptExactlyWhenReportedSo(data: CurrentData) throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    let current = try Store.inMemory()
    switch data {
    case .items:
      _ = try current.addItem(name: "今の項目", body: "今の中身", to: ItemGroup.ungroupedID, now: start)
    case .groupsAfterEarlierItems:
      try backup.restoreKeepingCurrent(file, into: store)
    case .groupsAfterEarlierGroups:
      let earlier = try Store.inMemory()
      _ = try earlier.addGroup(name: "前のグループ", icon: "tray")
      try backup.restoreKeepingCurrent(file, into: earlier)
    case .groupsAfterBrokenEarlierData:
      try Data("{".utf8).write(to: folder.appending(path: "before-restore.json"))
    case .groupsWithoutEarlierData, .nothing:
      break
    }
    if data != .items, data != .nothing { _ = try current.addGroup(name: "今のグループ", icon: "tray") }
    let before = try summary(current)

    let reported = try backup.keepsCurrentData(of: current)
    try backup.restoreKeepingCurrent(file, into: current)

    var isKept = false
    if let saved = backup.beforeRestore {
      let restored = try Store.inMemory()
      try backup.restore(saved, into: restored)
      isKept = try summary(restored) == before
    }
    #expect(isKept == data.isKept)
    #expect(reported == data.isKept)
  }

  @Test func restoredItemsLeaveHistory() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    try store.delete(store.rows(in: .all, query: "").map(\.id))
    for body in ["1", "履歴だけ"] { _ = try store.addItem(name: "", body: body, to: ItemGroup.unregisteredID) }
    try backup.restore(file, into: store)
    #expect(try store.rows(in: .history, query: "").map(\.preview) == ["履歴だけ"])
  }

  @Test func filesAreOwnerOnly() throws {
    try fill(store)
    let file = try #require(try backup.runIfNeeded(store: store, now: start))
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
  }
}
