import Foundation
import GRDB

public struct ImportReport: Equatable, Sendable {
  public var imported: Int
  public var alreadyExists: Int
  /// 文字が無くて取り込めなかったピンの名前。
  public var unsupported: [String]

  public init(imported: Int = 0, alreadyExists: Int = 0, unsupported: [String] = []) {
    self.imported = imported
    self.alreadyExists = alreadyExists
    self.unsupported = unsupported
  }
}

public enum MaccyImportError: Error {
  case notFound, accessDenied, unreadable
}

/// Maccy のピンを「グループなし」に取り込む。Maccy のファイルは写してから読み、書き換えない。
public struct MaccyImporter: Sendable {
  public static let defaultContainer = URL.homeDirectory.appending(path: "Library/Containers/org.p0deje.Maccy/Data")

  private struct Pin {
    let key: String
    let title: String
    let body: String?
  }

  private let container: URL

  public init(container: URL = Self.defaultContainer) {
    self.container = container
  }

  public func importPins(into store: Store) throws -> ImportReport {
    let pins: [Pin]
    do {
      pins = try readPins()
    } catch let error as CocoaError {
      switch error.code {
      case .fileReadNoPermission, .fileWriteNoPermission: throw MaccyImportError.accessDenied
      case .fileNoSuchFile, .fileReadNoSuchFile: throw MaccyImportError.notFound
      default: throw MaccyImportError.unreadable
      }
    } catch {
      throw MaccyImportError.unreadable
    }

    return try store.queue.write { db in
      var report = ImportReport()
      for pin in pins {
        guard let body = pin.body, !body.isBlank else {
          report.unsupported.append(pin.title)
          continue
        }
        let same = try Store.items(withHash: Store.hash(Data(body.utf8)), db)
        if same.contains(where: { $0.groupID != ItemGroup.unregisteredID }) {
          report.alreadyExists += 1
          continue
        }
        for item in same { try db.execute(sql: "DELETE FROM item WHERE id = ?", arguments: [item.id]) }
        let name = Self.isGenerated(title: pin.title, body: body) ? "" : pin.title
        try Store.insert(name: name, body: body, groupID: ItemGroup.ungroupedID, now: .now, db)
        report.imported += 1
      }
      return report
    }
  }

  // MARK: - 読み取り

  private func readPins() throws -> [Pin] {
    let files = FileManager.default
    let copy = files.temporaryDirectory.appending(path: "\(Leftovers.importPrefix)\(UUID().uuidString)")
    try files.createDirectory(at: copy, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: copy) }

    // 直近の変更は -wal にだけ残っていることがあるので、一緒に写す。
    let source = container.appending(path: "Library/Application Support/Maccy")
    let database = copy.appending(path: "Storage.sqlite")
    try files.copyItem(at: source.appending(path: "Storage.sqlite"), to: database)
    let wal = source.appending(path: "Storage.sqlite-wal")
    if files.fileExists(atPath: wal.path) {
      try files.copyItem(at: wal, to: copy.appending(path: "Storage.sqlite-wal"))
    }

    let pins = try DatabaseQueue(path: database.path).read { db in
      try Row.fetchAll(
        db,
        sql: """
          SELECT i.ZPIN AS pin, i.ZTITLE AS title,
            (SELECT c.ZVALUE FROM ZHISTORYITEMCONTENT c
             WHERE c.ZITEM = i.Z_PK AND c.ZTYPE = 'public.utf8-plain-text' LIMIT 1) AS body
          FROM ZHISTORYITEM i WHERE i.ZPIN IS NOT NULL ORDER BY i.Z_PK
          """
      ).map { row in
        let body: Data? = row["body"]
        return Pin(key: row["pin"], title: row["title"] ?? "", body: body.map { String(decoding: $0, as: UTF8.self) })
      }
    }

    // pinOrder に無いピンは、末尾に元の順で並べる。
    let order = pinOrder()
    return pins.enumerated().sorted {
      let left = order.firstIndex(of: $0.element.key) ?? order.count
      let right = order.firstIndex(of: $1.element.key) ?? order.count
      return (left, $0.offset) < (right, $1.offset)
    }.map(\.element)
  }

  private func pinOrder() -> [String] {
    struct PinOrder: Decodable { let pins: [String] }
    let url = container.appending(path: "Library/Preferences/org.p0deje.Maccy.plist")
    guard let data = try? Data(contentsOf: url),
      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
      let json = plist["pinOrder"] as? String
    else { return [] }
    return (try? JSONDecoder().decode(PinOrder.self, from: Data(json.utf8)))?.pins ?? []
  }

  /// Maccy が中身の先頭から自動で付けた名前か。空白と改行は、記号に置き換わっていることがある。
  private static func isGenerated(title: String, body: String) -> Bool {
    func normalized(_ text: some StringProtocol) -> String {
      String(text.filter { !$0.isWhitespace && !"·⏎⇥".contains($0) })
    }
    return normalized(title) == normalized(body.prefix(1000))
  }
}
