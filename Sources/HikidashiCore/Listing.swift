import Foundation
import GRDB

extension Store {
  /// 一覧に出す行を、範囲・検索語・並べ替えに従って返す。
  public func rows(in scope: ListScope, query: String) throws -> [ItemRow] {
    try queue.read { db in
      var (condition, arguments) = Self.condition(for: scope)
      if !query.isBlank {
        condition += " AND instr(item.searchText, ?) > 0"
        arguments += [query.foldedForSearch]
      }

      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT item.id, item.groupID, item.name, item.position, item.useCount, item.copiedAt, item.lineCount, item.preview
          FROM item JOIN itemGroup ON itemGroup.id = item.groupID
          WHERE \(condition)
          ORDER BY \(Self.order(for: scope))
          """,
        arguments: arguments
      ).map(ItemRow.init(row:))

      guard scope != .history else { return rows }
      switch try Self.sortMode(scope, db) {
      case .manual: return rows
      case .name: return rows.stableSorted { $0.sortName.localizedStandardCompare($1.sortName) == .orderedAscending }
      case .mostUsed: return rows.stableSorted { $0.useCount > $1.useCount }
      }
    }
  }

  private static func condition(for scope: ListScope) -> (String, StatementArguments) {
    switch scope {
    case .all: ("item.groupID <> ?", [ItemGroup.unregisteredID])
    case .group(let id): ("item.groupID = ?", [id])
    case .history: ("item.groupID = ?", [ItemGroup.unregisteredID])
    }
  }

  /// 「グループなし」は、自分で作ったグループの後に並べる。
  private static func order(for scope: ListScope) -> String {
    scope == .history
      ? "item.copiedAt DESC, item.id DESC"
      : "item.groupID = \(ItemGroup.ungroupedID), itemGroup.position, item.groupID, item.position, item.id"
  }
}

extension ItemRow {
  fileprivate init(row: Row) {
    self.init(
      id: row["id"], groupID: row["groupID"], name: row["name"], preview: row["preview"], lineCount: row["lineCount"],
      position: row["position"], useCount: row["useCount"], copiedAt: Date(timeIntervalSince1970: row["copiedAt"])
    )
  }

  fileprivate var sortName: String {
    name.isEmpty ? preview.trimmingCharacters(in: .whitespacesAndNewlines) : name
  }
}

extension Array {
  /// 同じ順位の要素は、元の並びを保つ。
  fileprivate func stableSorted(by isBefore: (Element, Element) -> Bool) -> [Element] {
    enumerated().sorted {
      if isBefore($0.element, $1.element) { return true }
      if isBefore($1.element, $0.element) { return false }
      return $0.offset < $1.offset
    }.map(\.element)
  }
}
