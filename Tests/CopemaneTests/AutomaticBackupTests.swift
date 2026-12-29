import CopemaneCore
import Foundation
import Testing
@testable import Copemane

@MainActor
@Suite final class AutomaticBackupTests {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  let store: Store
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  private var directory: URL { folder.appending(path: "Backups") }
  private var backup: Backup { Backup(directory: directory) }

  init() throws {
    store = try Store.inMemory()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func addItem() throws {
    _ = try store.addItem(name: "架空の名前", body: "架空の中身", to: ItemGroup.ungroupedID)
  }

  @Test func anUnwritablePlaceFailsAndTheNextRunSucceedsOnceItIsWritable() throws {
    try addItem()
    // 控えの保存先と同じ名前のファイルがあると、控えを書けない。
    try Data().write(to: directory)
    #expect(!AppDelegate.backUp(backup, store: store, now: now))
    try FileManager.default.removeItem(at: directory)
    #expect(AppDelegate.backUp(backup, store: store, now: now))
    #expect(try backup.list().count == 1)
  }

  @Test func havingNothingToBackUpIsNotAFailure() throws {
    #expect(AppDelegate.backUp(backup, store: store, now: now))
    #expect(try backup.list().isEmpty)
  }

  @Test func anExistingBackupForTheDayIsNotAFailure() throws {
    try addItem()
    try #require(try backup.runIfNeeded(store: store, now: now) != nil)
    #expect(AppDelegate.backUp(backup, store: store, now: now + 60))
    #expect(try backup.list().count == 1)
  }

  @Test func failingOnlyToRemoveUnusedImagesIsNotAFailure() throws {
    try addItem()
    try FileManager.default.createDirectory(at: directory.appending(path: "images"), withIntermediateDirectories: true)
    try Data("{".utf8).write(to: directory.appending(path: "before-restore.json"))
    #expect(throws: (any Error).self) { try backup.removeUnusedImages() }
    #expect(AppDelegate.backUp(backup, store: store, now: now))
    #expect(try backup.list().count == 1)
  }
}
