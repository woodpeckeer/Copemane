import Foundation
import Testing
@testable import HikidashiCore

@Suite final class RecoveryTests {
  let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  var path: String { folder.appending(path: "hikidashi.sqlite").path }
  init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
  deinit { try? FileManager.default.removeItem(at: folder) }

  private func makeBackup() throws -> URL {
    let source = try Store.inMemory()
    _ = try source.addItem(name: "控え", body: "中身", to: ItemGroup.ungroupedID)
    return try #require(try Backup(directory: folder.appending(path: "Backups")).runIfNeeded(store: source, now: .now))
  }

  @Test func brokenFileIsNotTouchedWhenOpening() throws {
    let broken = Data(repeating: 0x41, count: 5000)
    try broken.write(to: URL(filePath: path))
    #expect(throws: (any Error).self) { try Store(path: self.path) }
    #expect(try Data(contentsOf: URL(filePath: path)) == broken)
  }

  @Test func damagedPageIsDetected() throws {
    do {
      let store = try Store(path: path)
      for i in 0..<300 { _ = try store.addItem(name: "\(i)", body: String(repeating: "あ", count: 200), to: ItemGroup.ungroupedID) }
      try store.close()
    }
    let handle = try FileHandle(forUpdating: URL(filePath: path))
    try handle.seek(toOffset: 4096 * 10)
    try handle.write(contentsOf: Data(repeating: 0xFF, count: 4096 * 6))
    try handle.close()
    #expect(throws: (any Error).self) { try Store(path: self.path) }
  }

  @Test func restoringKeepsTheBrokenFile() throws {
    let broken = Data(repeating: 0x41, count: 5000)
    try broken.write(to: URL(filePath: path))
    let store = try Store.replacingBrokenFile(at: path, with: makeBackup(), now: .now)
    #expect(try store.rows(in: .all, query: "").map(\.name) == ["控え"])
    let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("broken") }
    #expect(kept.count == 1)
    #expect(try Data(contentsOf: kept[0]) == broken)
  }

  @Test func unreadableBackupIsSkipped() throws {
    try Data(repeating: 0x41, count: 5000).write(to: URL(filePath: path))
    let bad = folder.appending(path: "bad.json")
    try Data("{".utf8).write(to: bad)
    let good = try makeBackup()
    let (store, used) = try Store.replacingBrokenFile(at: path, withFirstReadableOf: [bad, good], now: .now)
    #expect(used == good)
    #expect(try store.rows(in: .all, query: "").map(\.name) == ["控え"])
  }

  @Test func deletedTextIsErasedFromTheFile() throws {
    let store = try Store(path: path)
    let secret = "SECRET-MARKER-"
    let ids = try (0..<50).map { try store.addItem(name: "", body: String(repeating: "\(secret)\($0) ", count: 200), to: ItemGroup.unregisteredID).id }
    #expect(try Data(contentsOf: URL(filePath: path)).range(of: Data(secret.utf8)) != nil)
    for id in ids { try store.delete(id) }
    #expect(try Data(contentsOf: URL(filePath: path)).range(of: Data(secret.utf8)) == nil)
  }

  @Test func missingOrEmptyFileIsNoticed() throws {
    #expect(Store.isDataMissing(at: path))
    try Data().write(to: URL(filePath: path))
    #expect(Store.isDataMissing(at: path))
    _ = try Store(path: path)
    #expect(!Store.isDataMissing(at: path))
  }

  @Test func existingFolderBecomesOwnerOnly() throws {
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    _ = try Store(path: path)
    let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
  }

  @Test func leftoversOfAForcedQuitAreRemoved() throws {
    let files = FileManager.default
    let temporary = folder.appending(path: "tmp")
    for name in ["restoring-1", "Backups", "tmp/hikidashi-import-1", "tmp/other"] {
      try files.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
    }
    Leftovers.remove(dataFolder: folder, temporaryFolder: temporary)
    #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == ["Backups", "tmp"])
    #expect(try files.contentsOfDirectory(atPath: temporary.path) == ["other"])
  }

  @Test func unreadableBackupLeavesEverythingAsItWas() throws {
    let broken = Data(repeating: 0x41, count: 5000)
    try broken.write(to: URL(filePath: path))
    let bad = folder.appending(path: "bad.json")
    try Data("{".utf8).write(to: bad)
    #expect(throws: (any Error).self) { try Store.replacingBrokenFile(at: self.path, with: bad, now: .now) }
    #expect(try Data(contentsOf: URL(filePath: path)) == broken)
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["hikidashi.sqlite", "bad.json"])
  }
}
