import Foundation

public struct ItemGroup: Identifiable, Equatable, Sendable {
  /// 履歴。画面では「-」で表す。
  public static let unregisteredID: Int64 = 0
  /// 登録済みで、グループを決めていないもの。
  public static let ungroupedID: Int64 = 1

  public let id: Int64
  public var name: String
  public var icon: String
  public var position: Int
}

public struct Item: Identifiable, Equatable, Sendable {
  public let id: Int64
  public var groupID: Int64
  public var name: String
  public var body: String
  public var position: Int
  public var useCount: Int
  public var copiedAt: Date
}

/// 一覧の 1 行。中身は先頭だけを持つ。
public struct ItemRow: Identifiable, Equatable, Sendable {
  public static let previewLength = 500

  public let id: Int64
  public let groupID: Int64
  public let name: String
  public let preview: String
  public let lineCount: Int
  public let position: Int
  public let useCount: Int
  public let copiedAt: Date

  public var isRegistered: Bool { groupID != ItemGroup.unregisteredID }
}

public enum ListScope: Hashable, Sendable {
  case all
  case group(Int64)
  case history
}

public enum SortMode: String, CaseIterable, Sendable {
  case manual, name, mostUsed
}

public enum StoreError: Error, Equatable {
  case emptyBody, emptyGroupName, duplicateGroupName, fixedGroup, unregisteredItem, notFound
}
