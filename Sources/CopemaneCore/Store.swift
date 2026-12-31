import CryptoKit
import Foundation
import GRDB

/// 項目とグループを 1 つの SQLite ファイルに保存する。
public final class Store: Sendable {
  let queue: DatabaseQueue

  public init(path: String) throws {
    let files = FileManager.default
    let folder = (path as NSString).deletingLastPathComponent
    try files.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
    var configuration = Configuration()
    // 消した中身がファイルの空き領域に残らないよう、0 で上書きする。
    configuration.prepareDatabase { try $0.execute(sql: "PRAGMA secure_delete = ON") }
    queue = try DatabaseQueue(path: path, configuration: configuration)
    let problem = try queue.read { try String.fetchOne($0, sql: "PRAGMA quick_check(1)") }
    guard problem == "ok" else { throw DatabaseError(resultCode: .SQLITE_CORRUPT, message: problem) }
    try Self.migrator.migrate(queue)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
  }

  init(queue: DatabaseQueue) throws {
    self.queue = queue
    try Self.migrator.migrate(queue)
  }

  /// ファイルが無いか、0 バイトか。開くと空のデータとして始まる。
  public static func isDataMissing(at path: String) -> Bool {
    let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int
    return (size ?? 0) == 0
  }

  public static func inMemory() throws -> Store {
    try Store(queue: DatabaseQueue())
  }

  // MARK: - 保存の形

  static var migrator: DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("最初の形") { db in
      try db.create(table: "itemGroup") { t in
        t.autoIncrementedPrimaryKey("id")
        t.column("name", .text).notNull()
        t.column("icon", .text).notNull()
        t.column("position", .integer).notNull()
      }
      // 固定のグループの名前は画面の言語で決まるため、空で入れる。
      for id in [ItemGroup.unregisteredID, ItemGroup.ungroupedID] {
        try db.execute(sql: "INSERT INTO itemGroup (id, name, icon, position) VALUES (?, '', '', 0)", arguments: [id])
      }

      // body は大きくなりうるので最後に置き、一覧を読むときに飛ばせるようにする。
      try db.create(table: "item") { t in
        t.autoIncrementedPrimaryKey("id")
        t.column("groupID", .integer).notNull().references("itemGroup")
        t.column("name", .text).notNull()
        t.column("position", .integer).notNull()
        t.column("useCount", .integer).notNull()
        t.column("copiedAt", .double).notNull()
        t.column("lineCount", .integer).notNull()
        t.column("bodyHash", .blob).notNull().indexed()
        t.column("preview", .text).notNull()
        t.column("searchText", .text).notNull()
        t.column("body", .text).notNull()
      }
      try db.create(index: "itemByGroup", on: "item", columns: ["groupID", "position"])

      try db.create(table: "scopeSort") { t in
        t.primaryKey("scope", .text)
        t.column("mode", .text).notNull()
      }
    }
    migrator.registerMigration("名前の無い項目に名前を付ける") { db in
      let rows = try Row.fetchAll(db, sql: "SELECT id, body FROM item WHERE groupID <> ? AND name = ''", arguments: [ItemGroup.unregisteredID])
      for row in rows {
        let body: String = row["body"], name = firstLine(of: body)
        try db.execute(
          sql: "UPDATE item SET name = ?, searchText = ? WHERE id = ?",
          arguments: [name, "\(name)\n\(body)".foldedForSearch, row["id"] as Int64]
        )
      }
    }
    migrator.registerMigration("画像を持つ項目") { db in
      try db.create(table: "itemImage") { t in
        t.primaryKey("itemID", .integer).references("item", onDelete: .cascade)
        t.column("width", .integer).notNull()
        t.column("height", .integer).notNull()
        t.column("byteCount", .integer).notNull()
        t.column("thumbnail", .blob).notNull()
        t.column("png", .blob).notNull()
      }
    }
    return migrator
  }

  // MARK: - 項目

  /// 1 つでも無ければ、エラーにする。
  public func items(_ ids: [Int64]) throws -> [Item] {
    try queue.read { db in try ids.map { try Self.existingItem($0, db) } }
  }

  public func item(_ id: Int64) throws -> Item? {
    try queue.read { try Self.item(id, $0) }
  }

  public func items(withSameBodyAs body: String) throws -> [Item] {
    try queue.read { try Self.items(withHash: Self.hash(Data(body.utf8)), $0) }
  }

  public func imageData(_ id: Int64) throws -> Data? {
    try queue.read { try Data.fetchOne($0, sql: "SELECT png FROM itemImage WHERE itemID = ?", arguments: [id]) }
  }

  public func thumbnail(_ id: Int64) throws -> Data? {
    try queue.read { try Data.fetchOne($0, sql: "SELECT thumbnail FROM itemImage WHERE itemID = ?", arguments: [id]) }
  }

  @discardableResult
  public func addItem(name: String, body: String, to groupID: Int64, now: Date = .now) throws -> Item {
    try queue.write { try Self.insert(name: name, body: body, groupID: groupID, now: now, $0) }
  }

  @discardableResult
  public func addImage(_ image: ImageContent, name: String, to groupID: Int64, now: Date = .now) throws -> Item {
    try queue.write { db in try Self.existingItem(Self.append(Item(image, name: name, groupID: groupID, now: now), db), db) }
  }

  public func updateName(_ id: Int64, _ name: String) throws {
    try queue.write { try Self.update(id, name: name, body: nil, $0) }
  }

  public func updateBody(_ id: Int64, _ body: String) throws {
    try queue.write { try Self.update(id, name: nil, body: body, $0) }
  }

  /// 名前と中身を一度に保存する。片方だけが変わった状態を残さない。
  public func updateItem(_ id: Int64, name: String, body: String) throws {
    try queue.write { try Self.update(id, name: name, body: body, $0) }
  }

  /// 渡した順で末尾へ移し、移す前の項目を返す。
  @discardableResult
  public func move(_ ids: [Int64], to groupID: Int64, now: Date) throws -> [Item] {
    try queue.write { db in
      var items = try ids.map { try Self.existingItem($0, db) }.filter { $0.groupID != groupID }
      // 履歴の画像は上限で消えるため、画像のデータも返す。
      if groupID == ItemGroup.unregisteredID { items = try items.map { try Self.withImageContent($0, db) } }
      let movedAt = try Self.latestCopyDate(now: now, db)
      for item in items {
        let copiedAt = groupID == ItemGroup.unregisteredID ? movedAt : item.copiedAt
        try db.execute(
          sql: "UPDATE item SET groupID = ?, position = ?, copiedAt = ? WHERE id = ?",
          arguments: [groupID, Self.nextPosition(in: groupID, db), copiedAt.timeIntervalSince1970, item.id]
        )
        if groupID == ItemGroup.unregisteredID {
          if item.name == Self.name(for: item) { try Self.setName("", of: item, db) }
        } else if item.name.isEmpty {
          try Self.setName(Self.name(for: item), of: item, db)
        }
      }
      return items
    }
  }

  /// 同じグループの中で、otherID の前へ動かす。nil なら末尾へ動かす。
  public func reorder(_ id: Int64, before otherID: Int64?) throws {
    try queue.write { db in
      let item = try Self.registeredItem(id, db)
      let ids = try Int64.fetchAll(db, sql: "SELECT id FROM item WHERE groupID = ? ORDER BY position, id", arguments: [item.groupID])
      for (position, id) in Self.moving(id, before: otherID, in: ids).enumerated() {
        try db.execute(sql: "UPDATE item SET position = ? WHERE id = ?", arguments: [position, id])
      }
    }
  }

  @discardableResult
  public func delete(_ ids: [Int64]) throws -> [Item] {
    try queue.write { db in
      let items = try ids.map { try Self.withImageContent(Self.existingItem($0, db), db) }
      for item in items { try db.execute(sql: "DELETE FROM item WHERE id = ?", arguments: [item.id]) }
      return items
    }
  }

  /// 削除か移動の前の状態へ戻す。残っている項目は、名前と中身を変えない。
  public func restore(_ items: [Item]) throws {
    try queue.write { db in
      for item in items { try Self.restore(item, db) }
    }
  }

  public func countUse(_ ids: [Int64]) throws {
    try queue.write { db in
      for id in ids { try db.execute(sql: "UPDATE item SET useCount = useCount + 1 WHERE id = ?", arguments: [id]) }
    }
  }

  // MARK: - グループ

  /// 自分で作ったグループだけを、並び順に返す。
  public func groups() throws -> [ItemGroup] {
    try queue.read { try Self.groups($0) }
  }

  @discardableResult
  public func addGroup(name: String, icon: String) throws -> ItemGroup {
    try queue.write { try Self.addGroup(name: name, icon: icon, $0) }
  }

  public func renameGroup(_ id: Int64, _ name: String) throws {
    try Self.requireUserGroup(id)
    try queue.write { db in
      let name = try Self.validGroupName(name, except: id, db)
      try db.execute(sql: "UPDATE itemGroup SET name = ? WHERE id = ?", arguments: [name, id])
    }
  }

  public func setGroupIcon(_ id: Int64, _ icon: String) throws {
    try Self.requireUserGroup(id)
    try queue.write { try $0.execute(sql: "UPDATE itemGroup SET icon = ? WHERE id = ?", arguments: [icon, id]) }
  }

  public func reorderGroup(_ id: Int64, before otherID: Int64?) throws {
    try Self.requireUserGroup(id)
    try queue.write { db in
      let ids = try Self.groups(db).map(\.id)
      for (position, id) in Self.moving(id, before: otherID, in: ids).enumerated() {
        try db.execute(sql: "UPDATE itemGroup SET position = ? WHERE id = ?", arguments: [position, id])
      }
    }
  }

  /// グループを消し、中の項目を「グループなし」の末尾へ移す。
  @discardableResult
  public func deleteGroup(_ id: Int64) throws -> DeletedGroup {
    try Self.requireUserGroup(id)
    return try queue.write { db in
      guard let group = try Self.groups(db).first(where: { $0.id == id }) else { throw StoreError.notFound }
      let items = try Self.registeredItems(db).filter { $0.groupID == id }
      let deleted = DeletedGroup(group: group, items: items, sortMode: try Self.sortMode(.group(id), db))
      let base = try Self.nextPosition(in: ItemGroup.ungroupedID, db)
      for (offset, item) in items.enumerated() {
        try db.execute(
          sql: "UPDATE item SET groupID = ?, position = ? WHERE id = ?",
          arguments: [ItemGroup.ungroupedID, base + offset, item.id]
        )
      }
      try db.execute(sql: "DELETE FROM scopeSort WHERE scope = ?", arguments: [ListScope.group(id).key])
      try db.execute(sql: "DELETE FROM itemGroup WHERE id = ?", arguments: [id])
      return deleted
    }
  }

  /// 削除したグループを作り直し、「グループなし」に残っている項目を元の順番で戻す。
  /// 同じ名前のグループが増えていたら、名前に番号を付ける。
  public func restoreGroup(_ deleted: DeletedGroup) throws {
    try queue.write { db in
      let group = deleted.group
      let taken = Set(try Self.groups(db).map(\.name))
      let name = ([group.name] + (2...taken.count + 2).map { "\(group.name) \($0)" }).first { !taken.contains($0) } ?? group.name
      try db.execute(
        sql: "INSERT INTO itemGroup (id, name, icon, position) VALUES (?, ?, ?, ?)",
        arguments: [group.id, name, group.icon, group.position]
      )
      for item in deleted.items {
        try db.execute(
          sql: "UPDATE item SET groupID = ?, position = ? WHERE id = ? AND groupID = ?",
          arguments: [group.id, item.position, item.id, ItemGroup.ungroupedID]
        )
      }
      try Self.setSortMode(deleted.sortMode, for: .group(group.id), db)
    }
  }

  // MARK: - 並べ替えの設定

  public func sortMode(_ scope: ListScope) throws -> SortMode {
    try queue.read { try Self.sortMode(scope, $0) }
  }

  public func setSortMode(_ mode: SortMode, for scope: ListScope) throws {
    try queue.write { try Self.setSortMode(mode, for: scope, $0) }
  }
}

// MARK: - 1 つのトランザクションの中で使う処理

extension Store {
  private static let selectItem = """
    SELECT item.id, groupID, name, body, position, useCount, copiedAt, width, height, byteCount
    FROM item LEFT JOIN itemImage ON itemImage.itemID = item.id
    """

  /// 「すべて」「グループなし」「履歴」の日本語名と英語名。表示の言語を変えても、自作のグループと重ならないようにする。
  private static let reservedNames: Set<String> = ["すべて", "all", "グループなし", "no group", "履歴", "history", "-"]

  static func item(_ id: Int64, _ db: Database) throws -> Item? {
    try Row.fetchOne(db, sql: "\(selectItem) WHERE item.id = ?", arguments: [id]).map(Item.init(row:))
  }

  static func items(withSameContentAs item: Item, _ db: Database) throws -> [Item] {
    try items(withHash: hash(item), db)
  }

  static func items(withHash hash: Data, _ db: Database) throws -> [Item] {
    try Row.fetchAll(db, sql: "\(selectItem) WHERE bodyHash = ? ORDER BY item.id", arguments: [hash])
      .map(Item.init(row:))
  }

  static func registeredItems(_ db: Database) throws -> [Item] {
    try Row.fetchAll(
      db,
      sql: "\(selectItem) WHERE groupID <> ? ORDER BY groupID, position, item.id",
      arguments: [ItemGroup.unregisteredID]
    ).map(Item.init(row:))
  }

  /// 控えに置く画像のファイル名。中身が同じなら同じ名前になる。
  static func imageName(for png: Data) -> String { imageName(hash: hash(png)) }

  private static func imageName(hash: Data) -> String { hash.map { String(format: "%02x", $0) }.joined() + ".png" }

  static func registeredImageNames(_ db: Database) throws -> [Int64: String] {
    try Row.fetchAll(
      db, sql: "SELECT id, bodyHash FROM item JOIN itemImage ON itemID = id WHERE groupID <> ?", arguments: [ItemGroup.unregisteredID]
    ).reduce(into: [:]) { $0[$1["id"]] = imageName(hash: $1["bodyHash"]) }
  }

  func registeredImage(named name: String) throws -> Data? {
    try queue.read { db in
      guard let id = try Self.registeredImageNames(db).first(where: { $0.value == name })?.key else { return nil }
      return try Data.fetchOne(db, sql: "SELECT png FROM itemImage WHERE itemID = ?", arguments: [id])
    }
  }

  static func existingItem(_ id: Int64, _ db: Database) throws -> Item {
    guard let item = try item(id, db) else { throw StoreError.notFound }
    return item
  }

  static func registeredItem(_ id: Int64, _ db: Database) throws -> Item {
    let item = try existingItem(id, db)
    guard item.groupID != ItemGroup.unregisteredID else { throw StoreError.unregisteredItem }
    return item
  }

  @discardableResult
  static func insert(name: String, body: String, groupID: Int64, now: Date, _ db: Database) throws -> Item {
    guard !body.isBlank else { throw StoreError.emptyBody }
    let item = Item(id: 0, groupID: groupID, name: name, body: body, position: 0, useCount: 0, copiedAt: now)
    return try existingItem(append(item, db), db)
  }

  /// グループの末尾に足し、付いた番号を返す。
  static func append(_ item: Item, _ db: Database) throws -> Int64 {
    var item = item
    item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
    return try insert(item, id: nil, groupID: item.groupID, position: nextPosition(in: item.groupID, db), db)
  }

  private static func withImageContent(_ item: Item, _ db: Database) throws -> Item {
    guard let image = item.image,
      let row = try Row.fetchOne(db, sql: "SELECT png, thumbnail FROM itemImage WHERE itemID = ?", arguments: [item.id])
    else { return item }
    var item = item
    item.image?.content = ImageContent(png: row["png"], thumbnail: row["thumbnail"], width: image.width, height: image.height)
    return item
  }

  /// 履歴に載せるコピーの日時。時計が戻っても、履歴の中で最新になる日時を返す。
  static func latestCopyDate(now: Date, _ db: Database) throws -> Date {
    let latest = try Double.fetchOne(db, sql: "SELECT MAX(copiedAt) FROM item WHERE groupID = ?", arguments: [ItemGroup.unregisteredID])
    guard let latest, latest > now.timeIntervalSince1970 else { return now }
    return Date(timeIntervalSince1970: latest + 0.001)
  }

  private static func restore(_ item: Item, _ db: Database) throws {
    let groupExists = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM itemGroup WHERE id = ?)", arguments: [item.groupID]) ?? false
    let groupID = groupExists ? item.groupID : ItemGroup.ungroupedID
    let position = groupExists ? item.position : try Self.nextPosition(in: groupID, db)
    if let current = try Self.item(item.id, db) {
      // 自動で付いた名前の取り外し
      if item.name.isEmpty, groupID == ItemGroup.unregisteredID, current.name == name(for: item) {
        try setName("", of: current, db)
      } else if groupID != ItemGroup.unregisteredID, current.name.isEmpty {
        try setName(item.name, of: current, db)
      }
      try db.execute(
        sql: "UPDATE item SET groupID = ?, position = ?, copiedAt = ? WHERE id = ?",
        arguments: [groupID, position, item.copiedAt.timeIntervalSince1970, item.id]
      )
    } else {
      // 削除の後に同じ中身がコピーされていても、一覧に 2 つ並べない。名前を付けた履歴は残す。
      try db.execute(sql: "DELETE FROM item WHERE groupID = ? AND bodyHash = ? AND name = ''", arguments: [ItemGroup.unregisteredID, hash(item)])
      try Self.insert(item, groupID: groupID, position: position, db)
    }
  }

  /// 番号を新しく振り、ほかの値はそのまま入れる。
  static func insertNew(_ item: Item, _ db: Database) throws {
    try insert(item, id: nil, groupID: item.groupID, position: item.position, db)
  }

  static func insert(_ item: Item, groupID: Int64, position: Int, _ db: Database) throws {
    try insert(item, id: item.id, groupID: groupID, position: position, db)
  }

  @discardableResult
  private static func insert(_ item: Item, id: Int64?, groupID: Int64, position: Int, _ db: Database) throws -> Int64 {
    let name = item.name.isEmpty && groupID != ItemGroup.unregisteredID ? name(for: item) : item.name
    try db.execute(
      sql: """
        INSERT INTO item (id, groupID, name, position, useCount, copiedAt, lineCount, bodyHash, preview, searchText, body)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
      arguments: [
        id, groupID, name, position, item.useCount, item.copiedAt.timeIntervalSince1970,
        lineCount(item.body), hash(item), preview(item.body), searchText(name: name, of: item), item.body,
      ]
    )
    let id = db.lastInsertedRowID
    if item.image != nil {
      guard let image = item.image?.content else { throw StoreError.missingImage }
      try db.execute(
        sql: "INSERT INTO itemImage (itemID, width, height, byteCount, thumbnail, png) VALUES (?, ?, ?, ?, ?, ?)",
        arguments: [id, image.width, image.height, image.png.count, image.thumbnail, image.png]
      )
    }
    return id
  }

  private static func setName(_ name: String, of item: Item, _ db: Database) throws {
    try db.execute(
      sql: "UPDATE item SET name = ?, searchText = ? WHERE id = ?",
      arguments: [name, searchText(name: name, of: item), item.id]
    )
  }

  private static func update(_ id: Int64, name: String?, body: String?, _ db: Database) throws {
    var item = try registeredItem(id, db)
    let typed = (name ?? item.name).trimmingCharacters(in: .whitespacesAndNewlines)
    // 画像の項目で直せるのは名前だけ。
    guard item.image == nil else { return try setName(typed.isEmpty ? self.name(for: item) : typed, of: item, db) }
    item.body = body ?? item.body
    guard !item.body.isBlank else { throw StoreError.emptyBody }
    let name = typed.isEmpty ? self.name(for: item) : typed
    try db.execute(
      sql: "UPDATE item SET name = ?, body = ?, preview = ?, lineCount = ?, bodyHash = ?, searchText = ? WHERE id = ?",
      arguments: [name, item.body, preview(item.body), lineCount(item.body), hash(item), searchText(name: name, of: item), id]
    )
  }

  static func groups(_ db: Database) throws -> [ItemGroup] {
    try Row.fetchAll(
      db,
      sql: "SELECT id, name, icon, position FROM itemGroup WHERE id NOT IN (?, ?) ORDER BY position, id",
      arguments: [ItemGroup.unregisteredID, ItemGroup.ungroupedID]
    ).map { ItemGroup(id: $0["id"], name: $0["name"], icon: $0["icon"], position: $0["position"]) }
  }

  static func addGroup(name: String, icon: String, _ db: Database) throws -> ItemGroup {
    let name = try validGroupName(name, except: nil, db)
    let position = (try groups(db).last?.position ?? -1) + 1
    try db.execute(sql: "INSERT INTO itemGroup (name, icon, position) VALUES (?, ?, ?)", arguments: [name, icon, position])
    return ItemGroup(id: db.lastInsertedRowID, name: name, icon: icon, position: position)
  }

  static func sortMode(_ scope: ListScope, _ db: Database) throws -> SortMode {
    try String.fetchOne(db, sql: "SELECT mode FROM scopeSort WHERE scope = ?", arguments: [scope.key])
      .flatMap(SortMode.init(rawValue:)) ?? .manual
  }

  static func setSortMode(_ mode: SortMode, for scope: ListScope, _ db: Database) throws {
    try db.execute(sql: "INSERT OR REPLACE INTO scopeSort (scope, mode) VALUES (?, ?)", arguments: [scope.key, mode.rawValue])
  }

  static func nextPosition(in groupID: Int64, _ db: Database) throws -> Int {
    try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(position), -1) + 1 FROM item WHERE groupID = ?", arguments: [groupID]) ?? 0
  }

  private static func requireUserGroup(_ id: Int64) throws {
    guard id != ItemGroup.unregisteredID, id != ItemGroup.ungroupedID else { throw StoreError.fixedGroup }
  }

  private static func validGroupName(_ name: String, except id: Int64?, _ db: Database) throws -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw StoreError.emptyGroupName }
    let isTaken = try groups(db).contains { $0.name == name && $0.id != id }
    guard !isTaken, !reservedNames.contains(name.lowercased()) else { throw StoreError.duplicateGroupName }
    return name
  }

  private static func moving(_ id: Int64, before otherID: Int64?, in ids: [Int64]) -> [Int64] {
    guard id != otherID else { return ids }
    var ids = ids.filter { $0 != id }
    ids.insert(id, at: otherID.flatMap(ids.firstIndex(of:)) ?? ids.endIndex)
    return ids
  }

  // MARK: - 書き込むときに計算して保存する値

  /// 名前の無い項目に付ける名前。画像は大きさにする。
  private static func name(for item: Item) -> String { item.image?.sizeText ?? firstLine(of: item.body) }

  private static func firstLine(of body: String) -> String {
    let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
    return String(text.prefix { !$0.isNewline }.prefix(100)).trimmingCharacters(in: .whitespaces)
  }

  private static func preview(_ body: String) -> String { String(body.prefix(ItemRow.previewLength)) }

  private static func lineCount(_ body: String) -> Int {
    body.trimmingCharacters(in: .newlines).reduce(1) { $1.isNewline ? $0 + 1 : $0 }
  }

  private static func hash(_ item: Item) -> Data { hash(item.image?.content?.png ?? Data(item.body.utf8)) }

  static func hash(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

  private static func searchText(name: String, of item: Item) -> String {
    let body = item.image.map { "画像 image \($0.sizeText) \($0.width)x\($0.height)" } ?? item.body
    return "\(name)\n\(body)".foldedForSearch
  }
}

extension Item {
  /// 元に戻すために持っている、画像の中身の大きさ
  public var keptImageBytes: Int { image?.content?.png.count ?? 0 }

  fileprivate init(row: Row) {
    self.init(
      id: row["id"], groupID: row["groupID"], name: row["name"], body: row["body"], image: ItemImage(row: row), position: row["position"],
      useCount: row["useCount"], copiedAt: Date(timeIntervalSince1970: row["copiedAt"])
    )
  }

  init(_ content: ImageContent, name: String, groupID: Int64, now: Date) {
    self.init(id: 0, groupID: groupID, name: name, body: "", image: ItemImage(content), position: 0, useCount: 0, copiedAt: now)
  }
}

extension ItemImage {
  init(_ content: ImageContent) {
    self.init(width: content.width, height: content.height, byteCount: content.png.count)
    self.content = content
  }

  init?(row: Row) {
    guard let width: Int = row["width"] else { return nil }
    self.init(width: width, height: row["height"], byteCount: row["byteCount"])
  }
}

extension ListScope {
  /// 並べ替えの設定を保存するときの名前。
  var key: String {
    switch self {
    case .all: "all"
    case .group(let id): "group:\(id)"
    case .history: "history"
    }
  }
}

extension String {
  var isBlank: Bool { allSatisfy(\.isWhitespace) }

  /// 大文字と小文字、全角と半角の違いを無くす。「ｶﾞ」と「ガ」のように文字数が違う表記も揃える。
  public var foldedForSearch: String {
    folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).precomposedStringWithCompatibilityMapping
  }
}
