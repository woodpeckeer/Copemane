import Foundation

public struct ItemGroup: Identifiable, Equatable, Sendable {
  /// 履歴。グループを選ぶ一覧では「-」と表す。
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
  /// 画像の項目では空
  public var body: String
  public var image: ItemImage?
  public var position: Int
  public var useCount: Int
  public var copiedAt: Date
}

/// グループの削除を戻すための、削除する前の状態。
public struct DeletedGroup: Sendable {
  public let group: ItemGroup
  let items: [Item]
  let sortMode: SortMode
}

/// 一覧の 1 行。中身は先頭だけを持つ。
public struct ItemRow: Identifiable, Equatable, Sendable {
  public static let previewLength = 500

  public let id: Int64
  public let groupID: Int64
  public let name: String
  public let preview: String
  public let lineCount: Int
  public let image: ItemImage?
  public let position: Int
  public let useCount: Int
  public let copiedAt: Date

  public init(
    id: Int64, groupID: Int64, name: String, preview: String, lineCount: Int, image: ItemImage? = nil, position: Int, useCount: Int,
    copiedAt: Date
  ) {
    self.id = id
    self.groupID = groupID
    self.name = name
    self.preview = preview
    self.lineCount = lineCount
    self.image = image
    self.position = position
    self.useCount = useCount
    self.copiedAt = copiedAt
  }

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
  case emptyBody, emptyGroupName, duplicateGroupName, fixedGroup, unregisteredItem, notFound, missingImage
}
