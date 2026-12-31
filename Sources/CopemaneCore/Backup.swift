import Foundation
import GRDB

/// 登録した項目とグループの控えを、1 日 1 つの JSON ファイルに残す。
/// 同じ画像は images フォルダに 1 つだけ置く。
public struct Backup: Sendable {
  private static let keptFiles = 7

  private static let version = 1

  private struct Contents: Codable {
    struct Group: Codable { let id: Int64, name: String, icon: String, position: Int }
    struct SavedItem: Codable {
      let groupID: Int64, name: String, body: String, position: Int
      var useCount: Int
      let copiedAt: Double
      /// 画像のファイル名
      var image: String?
    }
    var version = Backup.version
    let groups: [Group]
    var items: [SavedItem]
    var sorts: [String: String]

    /// 同じ内容かを比べるための値。使った回数と、並べ方の設定の違いは無視する。
    var digest: Data? {
      var copy = self
      for index in copy.items.indices { copy.items[index].useCount = 0 }
      copy.sorts = [:]
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      return try? Store.hash(encoder.encode(copy))
    }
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
    for old in try list(now: now).dropFirst(Self.keptFiles) { try FileManager.default.removeItem(at: old) }
    return file
  }

  private func write(_ contents: Contents, from store: Store, to file: URL) throws {
    try createFolder(directory)
    // 画像の無い控えを残さないよう、画像を先に書く。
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

  /// ファイルが無いか、壊れていれば nil。
  private static func image(_ name: String, in folder: URL) -> Data? {
    guard let data = try? Data(contentsOf: folder.appending(path: name)), Store.imageName(for: data) == name else { return nil }
    return data
  }

  /// どの控えからも使わない画像を消す。
  public func removeUnusedImages() throws {
    let files = FileManager.default, folder = images
    guard files.fileExists(atPath: folder.path) else { return }
    // 読めない控えがあれば、画像を 1 つも消さない。
    let used = Set(try (list() + [beforeRestore].compactMap(\.self)).flatMap { try Self.decode($0).items.compactMap(\.image) })
    for name in try files.contentsOfDirectory(atPath: folder.path) where !used.contains(name) {
      try files.removeItem(at: folder.appending(path: name))
    }
  }

  /// 控えのファイルを新しい順に返す。
  /// 時計が進んでいた間に作られた未来の日付の控えは、最新と扱わないよう最後に並べる。
  /// 明日の日付は、時差のある地域へ移ったときにもあるため、未来と扱わない。
  public func list(now: Date = .now) throws -> [URL] {
    let tomorrow = Self.fileName(for: now + 86_400)
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent.wholeMatch(of: /copemane-\d{4}-\d{2}-\d{2}\.json/) != nil }
      .sorted {
        let (first, second) = ($0.lastPathComponent, $1.lastPathComponent)
        return (first > tomorrow) == (second > tomorrow) ? first > second : first <= tomorrow
      }
  }

  private var beforeRestoreFile: URL { directory.appending(path: "before-restore.json") }

  /// 控えから戻す直前のデータを残したファイル。
  public var beforeRestore: URL? {
    FileManager.default.fileExists(atPath: beforeRestoreFile.path) ? beforeRestoreFile : nil
  }

  /// 控えから戻すときに、今のデータを残すか。
  public func keepsCurrentData(of store: Store) throws -> Bool { keeps(try Self.read(from: store)) }

  /// 控えの内容に入れ替え、戻せなかった画像の数を返す。
  @discardableResult
  public func restoreKeepingCurrent(_ file: URL, into store: Store) throws -> Int {
    let contents = try Self.decode(file)
    let current = try Self.read(from: store)
    if keeps(current) { try write(current, from: store, to: beforeRestoreFile) }
    let missingImages = try Self.replace(with: contents, imagesIn: Self.imageFolder(beside: file), in: store)
    rememberRestored(file, in: store)
    return missingImages
  }

  /// 直前に控えから戻したデータの digest
  private var restoredDigestFile: URL { directory.appending(path: "restored.sha256") }

  private func rememberRestored(_ file: URL, in store: Store) {
    try? FileManager.default.removeItem(at: restoredDigestFile)
    // 復元の前のデータに戻したときは、次の復元で失わないよう、控えから戻したデータとして扱わない。
    guard file.lastPathComponent != beforeRestoreFile.lastPathComponent else { return }
    if let digest = try? Self.read(from: store).digest { try? write(digest, to: restoredDigestFile) }
  }

  /// 空のデータは残さない。控えから戻したまま変えていないデータは、前回の復元の前のデータがあれば、上書きしない。
  /// グループだけのデータは、前回の復元の前に残した項目があれば、上書きしない。
  private func keeps(_ current: Contents) -> Bool {
    // 続けて復元したとき、最初の復元の前のデータを、控えから戻したデータで上書きしない。
    // 控えの画像が無いか壊れていれば、正常な画像は今のデータにしか無いため残す。
    let hasImages = current.items.compactMap(\.image).allSatisfy { Self.image($0, in: images) != nil }
    if beforeRestore != nil, hasImages, let digest = current.digest, digest == (try? Data(contentsOf: restoredDigestFile)) { return false }
    if !current.items.isEmpty { return true }
    let hasEarlierItems = beforeRestore.flatMap { try? Self.decode($0) }?.items.isEmpty == false
    return !current.groups.isEmpty && !hasEarlierItems
  }

  /// 登録した項目とグループを、控えの内容に入れ替える。履歴は残す。
  /// 画像を読めない項目は飛ばし、飛ばした数を返す。
  @discardableResult
  public func restore(_ file: URL, into store: Store) throws -> Int {
    try Self.replace(with: Self.decode(file), imagesIn: Self.imageFolder(beside: file), in: store)
  }

  private static func decode(_ file: URL) throws -> Contents {
    let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: file))
    guard contents.version == version else { throw CocoaError(.fileReadCorruptFile) }
    return contents
  }

  private static func replace(with contents: Contents, imagesIn folder: URL, in store: Store) throws -> Int {
    try store.queue.write { db in
      var missingImages = 0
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
          guard let content = Self.image(name, in: folder).flatMap({ ImageContent($0, maxByteCount: .max) }) else {
            missingImages += 1
            continue
          }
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
      return missingImages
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
    return String(format: "copemane-%04d-%02d-%02d.json", day.year ?? 0, day.month ?? 0, day.day ?? 0)
  }
}
