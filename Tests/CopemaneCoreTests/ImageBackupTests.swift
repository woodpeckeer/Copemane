import Foundation
import Testing
@testable import CopemaneCore

@Suite final class ImageBackupTests {
  /// アプリと同じ構成の保存場所
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  let store: Store
  let backup: Backup
  let start = Date(timeIntervalSince1970: 1_800_000_000)
  let image = TestImage.content(width: 30)
  var images: URL { folder.appending(path: "Backups/images") }

  init() throws {
    store = try Store.inMemory()
    backup = Backup(directory: folder.appending(path: "Backups"))
    try store.addImage(image, name: "図", to: ItemGroup.ungroupedID)
    try store.addItem(name: "文", body: "文字", to: ItemGroup.ungroupedID)
  }
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func run(day: Int = 0) throws -> URL {
    let file = try #require(try backup.runIfNeeded(store: store, now: start + Double(day) * 86_400))
    try backup.removeUnusedImages()
    return file
  }
  private func imageFiles() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: nil)
  }
  private func imageData(in store: Store) throws -> [Data?] {
    try store.rows(in: .all, query: "").map { try store.imageData($0.id) }
  }
  private func permissions(_ url: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
  }

  @Test func imageIsRestored() throws {
    let file = try run()
    let other = try Store.inMemory()
    #expect(try backup.restore(file, into: other) == 0)
    #expect(try other.rows(in: .all, query: "").map(\.name) == ["図", "文"])
    #expect(try imageData(in: other) == [image.png, nil])
  }

  @Test func sameImageIsStoredOnce() throws {
    _ = try run()
    _ = try run(day: 1)
    #expect(try imageFiles().count == 1)
    #expect(try permissions(images) == 0o700)
    #expect(try permissions(imageFiles()[0]) == 0o600)
  }

  @Test func brokenImageFileIsRewritten() throws {
    _ = try run()
    try Data("書きかけ".utf8).write(to: imageFiles()[0])
    let file = try run(day: 1)
    #expect(try backup.restore(file, into: Store.inMemory()) == 0)
  }

  @Test func backupIsNotMadeWithoutItsImages() throws {
    try FileManager.default.createDirectory(at: images.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: images)
    #expect(throws: (any Error).self) { try self.run() }
    #expect(try backup.list().isEmpty)
  }

  @Test func earlierBackupStaysWhenImagesCannotBeWritten() throws {
    let file = try run()
    try FileManager.default.removeItem(at: images)
    try Data().write(to: images)
    #expect(throws: (any Error).self) { try self.run(day: 1) }
    #expect(try backup.list().map(\.lastPathComponent) == [file.lastPathComponent])
  }

  @Test func otherItemsAreRestoredWithoutTheImageFile() throws {
    let file = try run()
    try Data("壊れた画像".utf8).write(to: imageFiles()[0])
    let other = try Store.inMemory()
    #expect(try backup.restore(file, into: other) == 1)
    #expect(try other.rows(in: .all, query: "").map(\.name) == ["文"])
  }

  @Test func imageStillInTheCurrentDataIsNotMissing() throws {
    let file = try run()
    try FileManager.default.removeItem(at: imageFiles()[0])
    #expect(try backup.restoreKeepingCurrent(file, into: store) == 0)
    #expect(try imageData(in: store) == [image.png, nil])
  }

  @Test func imageBrokenAfterARestoreIsWrittenAgain() throws {
    let file = try run()
    try store.delete(store.rows(in: .all, query: "").filter { $0.image != nil }.map(\.id))
    let withoutImage = try run(day: 1)
    try backup.restoreKeepingCurrent(file, into: store)
    try Data("壊れた画像".utf8).write(to: imageFiles()[0])
    try backup.restoreKeepingCurrent(withoutImage, into: store)
    #expect(try backup.restoreKeepingCurrent(file, into: store) == 0)
    #expect(try imageData(in: store) == [image.png, nil])
  }

  @Test func imagesAreKeptWhileABackupIsUnreadable() throws {
    let file = try run()
    try Data("{".utf8).write(to: file)
    #expect(throws: (any Error).self) { try self.backup.removeUnusedImages() }
    #expect(try imageFiles().count == 1)
  }

  @Test func onlyTheSameImageLeavesTheHistory() throws {
    let file = try run()
    let other = try Store.inMemory()
    try other.addImage(image, name: "", to: ItemGroup.unregisteredID)
    try other.addImage(TestImage.content(width: 40), name: "", to: ItemGroup.unregisteredID)
    try backup.restore(file, into: other)
    #expect(try other.rows(in: .history, query: "").map { $0.image?.width } == [40])
  }

  @Test func currentImagesReturnAfterRestoring() throws {
    let file = try run()
    try store.delete(store.rows(in: .all, query: "").map(\.id))
    let newer = TestImage.content(width: 50)
    try store.addImage(newer, name: "新しい図", to: ItemGroup.ungroupedID)
    try backup.restoreKeepingCurrent(file, into: store)
    #expect(try imageData(in: store) == [image.png, nil])
    try backup.restoreKeepingCurrent(#require(backup.beforeRestore), into: store)
    #expect(try imageData(in: store) == [newer.png])
  }

  @Test func unusedImageFilesAreRemoved() throws {
    _ = try run()
    let id = try store.rows(in: .all, query: "")[0].id
    try store.delete([id])
    for day in 1...6 { _ = try run(day: day) }
    #expect(try imageFiles().count == 1)
    _ = try run(day: 7)
    #expect(try imageFiles().isEmpty)
  }

  @Test func imagesInTheDataBeforeRestoringAreKept() throws {
    let file = try run()
    try backup.restoreKeepingCurrent(file, into: store)
    let id = try store.rows(in: .all, query: "")[0].id
    try store.delete([id])
    for day in 1...8 { _ = try run(day: day) }
    #expect(try imageFiles().count == 1)
  }

  @Test func brokenDatabaseIsReplacedWithImages() throws {
    let file = try run()
    let path = folder.appending(path: "copemane.sqlite").path
    try Data(repeating: 0x41, count: 5000).write(to: URL(filePath: path))
    let (restored, missingImages) = try Store.replacingBrokenFile(at: path, with: file, now: start)
    #expect(missingImages == 0)
    #expect(try imageData(in: restored) == [image.png, nil])
  }

  @Test func backupFromBeforeImagesIsRead() throws {
    let old = folder.appending(path: "copemane-2026-12-01.json")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(#"{"version":1,"groups":[],"items":[{"groupID":1,"name":"前","body":"文","position":0,"useCount":2,"copiedAt":5}],"sorts":{}}"#.utf8).write(to: old)
    try backup.restore(old, into: store)
    #expect(try store.rows(in: .all, query: "").map(\.name) == ["前"])
  }
}
