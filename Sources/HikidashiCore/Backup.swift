import Foundation
import GRDB

/// 登録した項目とグループの控えを、1 日 1 つの JSON ファイルに残す。
/// 画像は images フォルダに 1 つずつ置き、どの日の控えからも同じファイルを使う。
public struct Backup: Sendable {
  private static let keptFiles = 7

  private static let version = 1

  private struct Contents: Codable {
    struct Group: Codable { let id: Int64, name: String, icon: String, position: Int }
    struct SavedItem: Codable {
      let groupID: Int64, name: String, body: String, position: Int, useCount: Int, copiedAt: Double
      /// 画像のファイル名
      var image: String?
    }
    var version = Backup.version
    let groups: [Group]
    let items: [SavedItem]
    let sorts: [String: String]
  }

  private let directory: URL

  public init(directory: URL) {
    self.directory = directory
  }

  /// 今日の控えが無ければ作り、古い控えを消す。
  @discardableResult
  public func runIfNeeded(store: Store, now: Date) throws -> URL? {
    let file = directory.appending(path: Self.fileName(for: now))
    guard !FileManager.default.fileExists(atPath: file.path) else { return nil }

    // データが消えた後に空の控えを作り続けると、消える前の控えが 7 日で無くなる。
    let contents = try Self.read(from: store)
    guard !contents.items.isEmpty else { return nil }

    try write(contents, from: store, to: file)
    for old in try list().dropFirst(Self.keptFiles) { try FileManager.default.removeItem(at: old) }
    try removeUnusedImages()
    return file
  }

  private func write(_ contents: Contents, from store: Store, to file: URL) throws {
    try createFolder(directory)
    // 途中で止まっても画像の無い控えを残さないよう、画像を先に書く。
    try writeImages(contents.items.compactMap(\.image), from: store)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try write(encoder.encode(contents), to: file)
  }

  private func write(_ data: Data, to file: URL) throws {
    try data.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  private func createFolder(_ folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }

  // MARK: - 画像

  private var images: URL { directory.appending(path: "images") }

  private func writeImages(_ names: [String], from store: Store) throws {
    guard !names.isEmpty else { return }
    let folder = images
    try createFolder(folder)
    for name in names where Self.image(name, in: folder) == nil {
      guard let png = try store.registeredImage(named: name) else { throw StoreError.notFound }
      try write(png, to: folder.appending(path: name))
    }
  }

  /// 控えのファイルと同じ場所にある、画像のフォルダ
  private static func imageFolder(beside file: URL) -> URL { file.deletingLastPathComponent().appending(path: "images") }

  /// 名前どおりの中身でなければ nil。
  private static func image(_ name: String, in folder: URL) -> Data? {
    guard let data = try? Data(contentsOf: folder.appending(path: name)), Store.imageName(for: data) == name else { return nil }
    return data
  }

  /// 控えのうち、ファイルが無いか壊れていて戻せない画像の数
  public func missingImages(in file: URL) throws -> Int {
    let folder = Self.imageFolder(beside: file)
    return try Self.decode(file).items.compactMap(\.image).count { Self.image($0, in: folder) == nil }
  }

  private func removeUnusedImages() throws {
    let files = FileManager.default, folder = images
    guard files.fileExists(atPath: folder.path) else { return }
    // 読めない控えがあれば、ここで止めて画像を残す。
    let used = Set(try (list() + [beforeRestore].compactMap(\.self)).flatMap { try Self.decode($0).items.compactMap(\.image) })
    for name in try files.contentsOfDirectory(atPath: folder.path) where !used.contains(name) {
      try files.removeItem(at: folder.appending(path: name))
    }
  }

  /// 控えのファイルを新しい順に返す。
  public func list() throws -> [URL] {
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent.wholeMatch(of: /hikidashi-\d{4}-\d{2}-\d{2}\.json/) != nil }
      .sorted { $0.lastPathComponent > $1.lastPathComponent }
  }

  private var beforeRestoreFile: URL { directory.appending(path: "before-restore.json") }

  /// 控えから戻す直前のデータを残したファイル。
  public var beforeRestore: URL? {
    FileManager.default.fileExists(atPath: beforeRestoreFile.path) ? beforeRestoreFile : nil
  }

  /// 今のデータを残してから、控えの内容に入れ替える。
  public func restoreKeepingCurrent(_ file: URL, into store: Store) throws {
    let contents = try Self.decode(file)
    let current = try Self.read(from: store)
    // グループだけのデータで、前に残した項目を上書きしない。
    let keepsItems = beforeRestore.flatMap { try? Self.decode($0) }?.items.isEmpty == false
    if !current.items.isEmpty || (!current.groups.isEmpty && !keepsItems) {
      try write(current, from: store, to: beforeRestoreFile)
    }
    try Self.replace(with: contents, imagesIn: Self.imageFolder(beside: file), in: store)
  }

  /// 登録した項目とグループを、控えの内容に入れ替える。履歴は残す。
  /// 戻せない画像の項目は飛ばす。数は missingImages で調べる。
  public func restore(_ file: URL, into store: Store) throws {
    try Self.replace(with: Self.decode(file), imagesIn: Self.imageFolder(beside: file), in: store)
  }

  private static func decode(_ file: URL) throws -> Contents {
    let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: file))
    guard contents.version == version else { throw CocoaError(.fileReadCorruptFile) }
    return contents
  }

  private static func replace(with contents: Contents, imagesIn folder: URL, in store: Store) throws {
    try store.queue.write { db in
      let fixed: StatementArguments = [ItemGroup.unregisteredID, ItemGroup.ungroupedID]
      try db.execute(sql: "DELETE FROM item WHERE groupID <> ?", arguments: [ItemGroup.unregisteredID])
      try db.execute(sql: "DELETE FROM itemGroup WHERE id NOT IN (?, ?)", arguments: fixed)
      try db.execute(sql: "DELETE FROM scopeSort")

      for group in contents.groups {
        try db.execute(
          sql: "INSERT INTO itemGroup (id, name, icon, position) VALUES (?, ?, ?, ?)",
          arguments: [group.id, group.name, group.icon, group.position]
        )
      }
      for saved in contents.items {
        var image: ItemImage?
        if let name = saved.image {
          guard let content = Self.image(name, in: folder).flatMap({ ImageContent($0, maxByteCount: .max) }) else { continue }
          image = ItemImage(content)
        }
        let item = Item(
          id: 0, groupID: saved.groupID, name: saved.name, body: saved.body, image: image, position: saved.position,
          useCount: saved.useCount, copiedAt: Date(timeIntervalSince1970: saved.copiedAt)
        )
        try Store.insertNew(item, db)
      }
      // 登録した項目と同じ中身の履歴は消す。
      try db.execute(
        sql: "DELETE FROM item WHERE groupID = ? AND bodyHash IN (SELECT bodyHash FROM item WHERE groupID <> ?)",
        arguments: [ItemGroup.unregisteredID, ItemGroup.unregisteredID]
      )
      for (scope, mode) in contents.sorts {
        try db.execute(sql: "INSERT INTO scopeSort (scope, mode) VALUES (?, ?)", arguments: [scope, mode])
      }
    }
  }

  private static func read(from store: Store) throws -> Contents {
    try store.queue.read { db in
      let names = try Store.registeredImageNames(db)
      return Contents(
        groups: try Store.groups(db).map { .init(id: $0.id, name: $0.name, icon: $0.icon, position: $0.position) },
        items: try Store.registeredItems(db).map {
          .init(
            groupID: $0.groupID, name: $0.name, body: $0.body, position: $0.position, useCount: $0.useCount,
            copiedAt: $0.copiedAt.timeIntervalSince1970, image: names[$0.id]
          )
        },
        sorts: try Row.fetchAll(db, sql: "SELECT scope, mode FROM scopeSort").reduce(into: [:]) { $0[$1["scope"]] = $1["mode"] }
      )
    }
  }

  private static func fileName(for date: Date) -> String {
    let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
    return String(format: "hikidashi-%04d-%02d-%02d.json", day.year ?? 0, day.month ?? 0, day.day ?? 0)
  }
}
