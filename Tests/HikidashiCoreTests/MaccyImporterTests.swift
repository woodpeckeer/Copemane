import Foundation
import GRDB
import Testing
@testable import HikidashiCore

@Suite final class MaccyImporterTests {
  struct Pin { var key: String?; var title: String; var body: String?; var type = "public.utf8-plain-text" }

  let container = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  let store: Store
  var source: DatabaseQueue?
  var databaseURL: URL { container.appending(path: "Library/Application Support/Maccy/Storage.sqlite") }

  init() throws { store = try Store.inMemory() }
  deinit { try? FileManager.default.removeItem(at: container) }

  /// Maccy 2.8.0 と同じ形の保存データを作る。
  private func makeSource(_ pins: [Pin], order: [String]? = nil, wal: Bool = false) throws {
    let files = FileManager.default
    try files.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let preferences = container.appending(path: "Library/Preferences")
    try files.createDirectory(at: preferences, withIntermediateDirectories: true)
    let json = String(decoding: try JSONSerialization.data(withJSONObject: ["pins": order ?? pins.compactMap(\.key)]), as: UTF8.self)
    try PropertyListSerialization.data(fromPropertyList: ["pinOrder": json], format: .binary, options: 0)
      .write(to: preferences.appending(path: "org.p0deje.Maccy.plist"))

    let queue = try DatabaseQueue(path: databaseURL.path)
    if wal {
      try queue.writeWithoutTransaction { db in
        _ = try String.fetchOne(db, sql: "PRAGMA journal_mode = WAL")
        try db.execute(sql: "PRAGMA wal_autocheckpoint = 0")
      }
      source = queue
    }
    try queue.write { db in
      try db.execute(sql: """
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER PRIMARY KEY, ZPIN VARCHAR, ZTITLE VARCHAR);
        CREATE TABLE ZHISTORYITEMCONTENT (Z_PK INTEGER PRIMARY KEY, ZITEM INTEGER, ZTYPE VARCHAR, ZVALUE BLOB);
        """)
      for (index, pin) in pins.enumerated() {
        try db.execute(sql: "INSERT INTO ZHISTORYITEM VALUES (?, ?, ?)", arguments: [index + 1, pin.key, pin.title])
        try db.execute(
          sql: "INSERT INTO ZHISTORYITEMCONTENT (ZITEM, ZTYPE, ZVALUE) VALUES (?, ?, ?)",
          arguments: [index + 1, pin.type, pin.body.map { Data($0.utf8) }])
      }
    }
  }
  private func names() throws -> [String] { try store.rows(in: .group(ItemGroup.ungroupedID), query: "").map(\.name) }
  private func importPins() throws -> ImportReport { try MaccyImporter(container: container).importPins(into: store) }

  @Test func importsPinsInOrder() throws {
    try makeSource([Pin(key: "b", title: "一", body: "1"), Pin(key: "x", title: "順番なし", body: "2"), Pin(key: "c", title: "二", body: "3")], order: ["c", "b"])
    #expect(try importPins() == ImportReport(imported: 3))
    #expect(try names() == ["二", "一", "順番なし"])
  }

  @Test func historyIsNotImported() throws {
    try makeSource([Pin(key: nil, title: "履歴", body: "1"), Pin(key: "b", title: "ピン", body: "2")])
    #expect(try importPins().imported == 1)
    #expect(try names() == ["ピン"])
  }

  @Test(arguments: [
    ("1 行目⏎⇥2 行目", "1 行目\n\t2 行目", "1 行目"), ("··前の空白", "  前の空白", "前の空白"), ("付けた名前", "中身", "付けた名前"), ("中身", "中身の続き", "中身"),
  ])
  func generatedTitleBecomesTheFirstLine(title: String, body: String, expected: String) throws {
    try makeSource([Pin(key: "b", title: title, body: body)])
    _ = try importPins()
    #expect(try names() == [expected])
  }

  @Test func generatedTitleOfLongTextBecomesTheFirstLine() throws {
    let body = String(repeating: "長", count: 3000)
    try makeSource([Pin(key: "b", title: String(body.prefix(1000)), body: body)])
    _ = try importPins()
    #expect(try names().map(\.count) == [100])
  }

  @Test func importingTwiceAddsNothing() throws {
    try makeSource([Pin(key: "b", title: "一", body: "1"), Pin(key: "c", title: "二", body: "2")])
    _ = try importPins()
    #expect(try importPins() == ImportReport(alreadyExists: 2))
    #expect(try names().count == 2)
  }

  @Test func importedTextLeavesHistory() throws {
    _ = try store.addItem(name: "", body: "1", to: ItemGroup.unregisteredID)
    try makeSource([Pin(key: "b", title: "一", body: "1")])
    #expect(try importPins().imported == 1)
    #expect(try store.rows(in: .history, query: "").isEmpty)
  }

  @Test func readsUncheckpointedChanges() throws {
    try makeSource([Pin(key: "b", title: "まだ本体に無い", body: "1")], wal: true)
    #expect(try Data(contentsOf: databaseURL).count < 8192)
    #expect(try importPins().imported == 1)
  }

  @Test func sourceFilesAreUntouched() throws {
    try makeSource([Pin(key: "b", title: "一", body: "1")], wal: true)
    func snapshot() throws -> [String: Data] {
      let paths = try FileManager.default.subpathsOfDirectory(atPath: container.path)
      return paths.reduce(into: [:]) { $0[$1] = try? Data(contentsOf: container.appending(path: $1)) }
    }
    let before = try snapshot()
    _ = try importPins()
    #expect(try snapshot() == before)
  }

  @Test func pinWithoutTextIsReported() throws {
    try makeSource([Pin(key: "b", title: "画像", body: "x", type: "public.png"), Pin(key: "c", title: "空", body: " ")])
    let report = try importPins()
    #expect(report.imported == 0)
    #expect(report.unsupported == ["画像", "空"])
  }

  @Test func missingContainer() {
    #expect(throws: MaccyImportError.notFound) { try importPins() }
  }

  @Test func deniedContainer() throws {
    try makeSource([Pin(key: "b", title: "一", body: "1")])
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: databaseURL.path)
    #expect(throws: MaccyImportError.accessDenied) { try importPins() }
  }

  @Test func brokenSource() throws {
    try makeSource([])
    try Data(repeating: 0x41, count: 5000).write(to: databaseURL)
    #expect(throws: MaccyImportError.unreadable) { try importPins() }
  }
}
