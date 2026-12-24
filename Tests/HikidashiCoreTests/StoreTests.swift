import Foundation
import Testing
@testable import HikidashiCore

private let unregistered = ItemGroup.unregisteredID
private let ungrouped = ItemGroup.ungroupedID

@Suite struct StoreTests {
  let store: Store
  init() throws { store = try Store.inMemory() }

  @Test func newStoreHasNoUserGroups() throws {
    #expect(try store.groups().isEmpty)
  }

  @Test func deletingGroupMovesItemsToUngrouped() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let kept = try store.addItem(name: "元からある", body: "x", to: ungrouped)
    let a = try store.addItem(name: "a", body: "1", to: mail.id)
    let b = try store.addItem(name: "b", body: "2", to: mail.id)
    try store.deleteGroup(mail.id)
    #expect(try store.groups().isEmpty)
    #expect(try store.rows(in: .group(ungrouped), query: "").map(\.id) == [kept.id, a.id, b.id])
  }

  @Test(arguments: [ItemGroup.unregisteredID, ItemGroup.ungroupedID])
  func fixedGroupsCannotBeChanged(id: Int64) {
    #expect(throws: StoreError.fixedGroup) { try store.renameGroup(id, "別名") }
    #expect(throws: StoreError.fixedGroup) { try store.deleteGroup(id) }
    #expect(throws: StoreError.fixedGroup) { try store.setGroupIcon(id, "star") }
  }

  @Test func groupNamesAreUnique() throws {
    let mail = try store.addGroup(name: " メール ", icon: "tray")
    #expect(mail.name == "メール")
    let other = try store.addGroup(name: "コマンド", icon: "tray")
    #expect(throws: StoreError.duplicateGroupName) { try store.addGroup(name: "メール", icon: "tray") }
    #expect(throws: StoreError.duplicateGroupName) { try store.renameGroup(other.id, "メール") }
    #expect(throws: StoreError.emptyGroupName) { try store.addGroup(name: " \n", icon: "tray") }
    try store.renameGroup(mail.id, "メール")
  }

  @Test(arguments: ["すべて", "All", "all", "グループなし", "No Group", "履歴", "History", "-"])
  func fixedNamesAreReserved(name: String) {
    #expect(throws: StoreError.duplicateGroupName) { try store.addGroup(name: name, icon: "tray") }
  }

  @Test func groupsCanBeReordered() throws {
    let a = try store.addGroup(name: "a", icon: "tray"), b = try store.addGroup(name: "b", icon: "tray")
    let c = try store.addGroup(name: "c", icon: "tray")
    try store.reorderGroup(c.id, before: a.id)
    #expect(try store.groups().map(\.name) == ["c", "a", "b"])
    try store.reorderGroup(c.id, before: nil)
    #expect(try store.groups().map(\.name) == ["a", "b", "c"])
    _ = b
  }

  @Test func historyItemsCannotBeEdited() throws {
    let item = try store.addItem(name: "", body: "元の文字", to: unregistered)
    #expect(throws: StoreError.unregisteredItem) { try store.updateName(item.id, "名前") }
    #expect(throws: StoreError.unregisteredItem) { try store.updateBody(item.id, "別の文字") }
    #expect(try store.item(item.id) == item)
  }

  @Test func unregisteringKeepsNameAndRefreshesDate() throws {
    let item = try store.addItem(name: "名前", body: "x", to: ungrouped, now: Date(timeIntervalSince1970: 100))
    try store.move([item.id], to: unregistered, now: Date(timeIntervalSince1970: 900))
    let moved = try #require(try store.item(item.id))
    #expect(moved.name == "名前")
    #expect(moved.groupID == unregistered)
    #expect(moved.copiedAt == Date(timeIntervalSince1970: 900))
  }

  @Test func emptyBodyIsRejected() throws {
    #expect(throws: StoreError.emptyBody) { try store.addItem(name: "n", body: " \n\t", to: ungrouped) }
    let item = try store.addItem(name: "n", body: "元", to: ungrouped)
    #expect(throws: StoreError.emptyBody) { try store.updateBody(item.id, "\n") }
    #expect(try store.item(item.id)?.body == "元")
  }

  @Test func nameAndBodyAreSavedTogether() throws {
    let item = try store.addItem(name: "旧名", body: "旧本文", to: ungrouped)
    #expect(throws: StoreError.emptyBody) { try store.updateItem(item.id, name: "新名", body: " ") }
    #expect(try store.item(item.id) == item)
    try store.updateItem(item.id, name: "新名", body: "新本文")
    let updated = try store.item(item.id)
    #expect(updated?.name == "新名")
    #expect(updated?.body == "新本文")
    #expect(try store.rows(in: .all, query: "新名\n新本文").count == 1)
  }

  @Test func deleteAndRestoreRoundTrip() throws {
    let first = try store.addItem(name: "1", body: "a", to: ungrouped)
    let second = try store.addItem(name: "2", body: "b", to: ungrouped)
    try store.countUse([first.id])
    let before = try store.item(first.id)
    let deleted = try store.delete([first.id])
    #expect(try store.item(first.id) == nil)
    try store.restore(deleted)
    #expect(try store.item(first.id) == before)
    #expect(try store.rows(in: .group(ungrouped), query: "").map(\.id) == [first.id, second.id])
  }

  @Test func restoringMovedItemKeepsLaterEdits() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let item = try store.addItem(name: "前", body: "a", to: mail.id)
    try store.move([item.id], to: ungrouped, now: .now)
    try store.updateName(item.id, "後")
    try store.restore([item])
    let restored = try #require(try store.item(item.id))
    #expect(restored.groupID == mail.id)
    #expect(restored.name == "後")
  }

  @Test func restoringIntoDeletedGroupFallsBackToUngrouped() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let item = try store.addItem(name: "", body: "a", to: mail.id)
    let deleted = try store.delete([item.id])
    try store.deleteGroup(mail.id)
    try store.restore(deleted)
    #expect(try store.item(item.id)?.groupID == ungrouped)
  }

  @Test func movedItemGoesToTheEnd() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let old = try store.addItem(name: "", body: "a", to: mail.id)
    let item = try store.addItem(name: "", body: "b", to: ungrouped)
    try store.move([item.id], to: mail.id, now: .now)
    #expect(try store.rows(in: .group(mail.id), query: "").map(\.id) == [old.id, item.id])
  }

  @Test func severalItemsMoveTogetherAndComeBack() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let there = try store.addItem(name: "元からある", body: "0", to: mail.id)
    let a = try store.addItem(name: "a", body: "1", to: ungrouped)
    let b = try store.addItem(name: "b", body: "2", to: unregistered)
    let before = try store.move([b.id, there.id, a.id], to: mail.id, now: .now)
    #expect(before == [b, a])
    #expect(try store.rows(in: .group(mail.id), query: "").map(\.id) == [there.id, b.id, a.id])
    try store.restore(before)
    #expect(try store.item(a.id) == a)
    #expect(try store.item(b.id) == b)
  }

  @Test func severalItemsAreDeletedTogetherAndComeBack() throws {
    let ids = try ["1", "2", "3"].map { try store.addItem(name: "", body: $0, to: ungrouped).id }
    let deleted = try store.delete([ids[0], ids[2]])
    #expect(try store.rows(in: .all, query: "").map(\.id) == [ids[1]])
    try store.restore(deleted)
    #expect(try store.rows(in: .all, query: "").map(\.id) == ids)
  }

  @Test func nothingChangesWhenOneOfTheItemsIsMissing() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    let a = try store.addItem(name: "a", body: "1", to: ungrouped)
    #expect(throws: StoreError.notFound) { try store.move([a.id, 999], to: mail.id, now: .now) }
    #expect(throws: StoreError.notFound) { try store.delete([a.id, 999]) }
    #expect(try store.item(a.id) == a)
  }

  @Test func itemsCanBeReorderedInsideTheirGroup() throws {
    let ids = try ["a", "b", "c"].map { try store.addItem(name: "", body: $0, to: ungrouped).id }
    try store.reorder(ids[2], before: ids[0])
    #expect(try store.rows(in: .group(ungrouped), query: "").map(\.id) == [ids[2], ids[0], ids[1]])
    try store.reorder(ids[2], before: nil)
    #expect(try store.rows(in: .group(ungrouped), query: "").map(\.id) == ids)
  }

  @Test func largeBodyIsStoredInFull() throws {
    let body = String(repeating: "あいうえお12345\n", count: 220_000)
    #expect(body.utf8.count > 4_500_000)
    let item = try store.addItem(name: "", body: body, to: ungrouped)
    #expect(try store.item(item.id)?.body == body)
  }

  @Test func derivedColumnsFollowEdits() throws {
    let item = try store.addItem(name: "旧名", body: "旧本文", to: ungrouped)
    try store.updateName(item.id, "新名")
    try store.updateBody(item.id, "新本文\n2 行目")
    let row = try #require(try store.rows(in: .all, query: "").first)
    #expect(row.lineCount == 2)
    #expect(row.preview == "新本文\n2 行目")
    #expect(try store.items(withSameBodyAs: "新本文\n2 行目").map(\.id) == [item.id])
    #expect(try store.items(withSameBodyAs: "旧本文").isEmpty)
    #expect(try store.rows(in: .all, query: "新名").count == 1)
    #expect(try store.rows(in: .all, query: "旧").isEmpty)
  }

  @Test func sortModeIsRememberedPerScope() throws {
    let mail = try store.addGroup(name: "メール", icon: "tray")
    #expect(try store.sortMode(.all) == .manual)
    try store.setSortMode(.name, for: .group(mail.id))
    #expect(try store.sortMode(.group(mail.id)) == .name)
    #expect(try store.sortMode(.all) == .manual)
  }

  @Test func brokenFileIsNotTouched() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let broken = Data(repeating: 0x41, count: 5000)
    try broken.write(to: url)
    #expect(throws: (any Error).self) { try Store(path: url.path) }
    #expect(try Data(contentsOf: url) == broken)
  }

  @Test func filesAreReadableOnlyByTheOwner() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "a.sqlite").path
    _ = try Store(path: path)
    func mode(_ path: String) throws -> Int? { try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int }
    #expect(try mode(path) == 0o600)
    #expect(try mode(folder.path) == 0o700)
  }

  // MARK: - 名前の無い項目

  @Test func undoingARegistrationKeepsTheEditedBodySearchable() throws {
    let id = try store.addItem(name: "", body: "abc", to: ItemGroup.unregisteredID).id
    let before = try store.move([id], to: ItemGroup.ungroupedID, now: .now)
    try store.updateBody(id, "xyz")
    try store.restore(before)
    #expect(try store.rows(in: .history, query: "xyz").map(\.id) == [id])
    #expect(try store.rows(in: .history, query: "abc").isEmpty)
  }

  @Test func registeredItemsGetTheirNameFromTheBody() throws {
    let added = try store.addItem(name: " ", body: "\n  1 行目 \n2 行目", to: ungrouped)
    #expect(added.name == "1 行目")
    try store.updateName(added.id, "付けた名前")
    try store.updateName(added.id, "")
    #expect(try store.item(added.id)?.name == "1 行目")
    #expect(try store.addItem(name: "", body: String(repeating: "あ", count: 300), to: ungrouped).name.count == 100)
  }

  @Test func historyGetsANameOnlyWhileRegistered() throws {
    let item = try store.addItem(name: "", body: "コピー", to: unregistered)
    #expect(item.name == "")
    let before = try store.move([item.id], to: ungrouped, now: .now)
    #expect(try store.item(item.id)?.name == "コピー")
    try store.restore(before)
    #expect(try store.item(item.id)?.name == "")
  }

  @Test func unregisteringRemovesOnlyTheAutomaticName() throws {
    let ids = try ["コピー", "別のコピー"].map { try store.addItem(name: "", body: $0, to: unregistered).id }
    try store.move(ids, to: ungrouped, now: .now)
    try store.updateName(ids[1], "付けた名前")
    let before = try store.move(ids, to: unregistered, now: .now)
    #expect(try ids.map { try store.item($0)?.name } == ["", "付けた名前"])
    try store.restore(before)
    #expect(try ids.map { try store.item($0)?.name } == ["コピー", "付けた名前"])
  }

  @Test func editingTheBodyKeepsTheAutomaticName() throws {
    let id = try store.addItem(name: "", body: "前の値", to: ungrouped).id
    try store.updateItem(id, name: "前の値", body: "新しい値")
    #expect(try store.item(id)?.name == "前の値")
  }

  @Test func undoingARegistrationKeepsATypedName() throws {
    let item = try store.addItem(name: "", body: "コピー", to: unregistered)
    let before = try store.move([item.id], to: ungrouped, now: .now)
    try store.updateName(item.id, "付けた名前")
    try store.restore(before)
    #expect(try store.item(item.id)?.name == "付けた名前")
  }

  @Test func openingOlderDataNamesTheUnnamedItems() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "a.sqlite").path
    let old = try Store(path: path)
    let ids = try [ungrouped, unregistered].map { try old.addItem(name: "", body: "中身", to: $0).id }
    try old.queue.write { db in
      try db.execute(sql: "UPDATE item SET name = ''")
      try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = '名前の無い項目に名前を付ける'")
    }
    try old.close()
    let new = try Store(path: path)
    #expect(try ids.map { try new.item($0)?.name } == ["中身", ""])
  }
}
