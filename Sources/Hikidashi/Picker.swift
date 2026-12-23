import Foundation
import HikidashiCore

/// 絞り込める一覧と右クリックのメニューに出す 1 項目。
@MainActor
struct PickerEntry {
  let title: String
  var icon: String?
  var shortcut: String?
  var isCurrent = false
  /// 選んだ項目の一部だけが当てはまる。
  var isPartlyCurrent = false
  let run: () -> Void

  init(title: String, icon: String? = nil, shortcut: String? = nil, isCurrent: Bool = false, run: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.shortcut = shortcut
    self.isCurrent = isCurrent
    self.run = run
  }
}

/// 絞り込める一覧の状態。
@MainActor
final class PickerState {
  var filter = "" {
    didSet { selectedIndex = 0 }
  }
  private(set) var selectedIndex = 0
  private let entries: [PickerEntry]

  init(entries: [PickerEntry]) {
    self.entries = entries
  }

  var visible: [PickerEntry] {
    let filter = filter.trimmingCharacters(in: .whitespaces).foldedForSearch
    return filter.isEmpty ? entries : entries.filter { $0.title.foldedForSearch.contains(filter) }
  }

  func move(by offset: Int) { select(selectedIndex + offset) }

  func select(_ index: Int) { selectedIndex = min(max(index, 0), max(visible.count - 1, 0)) }

  func runSelected() {
    let visible = visible
    if visible.indices.contains(selectedIndex) { visible[selectedIndex].run() }
  }
}

extension MainModel {
  private static let icons = [
    "folder", "envelope", "terminal", "star", "heart", "bookmark", "tag", "doc.text", "link", "globe", "person", "building.2",
    "house", "cart", "creditcard", "calendar", "clock", "phone", "bubble.left", "lightbulb", "hammer", "paintbrush", "photo",
    "music.note", "airplane", "book", "graduationcap", "key", "flag", "bolt",
  ]

  /// 選んだ項目の移し先。
  func groupEntries() -> [PickerEntry] {
    let rows = selectedRows
    let current = Set(rows.map(\.groupID))
    guard !rows.isEmpty else { return [] }
    let targets: [(Int64, String, String)] =
      groups.map { ($0.id, $0.name, $0.icon) }
      + [(ItemGroup.ungroupedID, L10n.text("scope.ungrouped"), "tray")]
      + (rows.contains(where: \.isRegistered) ? [(ItemGroup.unregisteredID, L10n.text("picker.unregister"), "clock.arrow.circlepath")] : [])
    return targets.map { id, title, icon in
      var entry =      PickerEntry(title: title, icon: icon, isCurrent: current == [id]) { [weak self] in self?.move(rowIDs: rows.map(\.id), to: id) }
      entry.isPartlyCurrent = current.count > 1 && current.contains(id)
      return entry
    }
  }

  /// 選んだ項目かグループに使える操作。右クリックのメニューにも使う。
  func actionEntries() -> [PickerEntry] {
    focus == .groups ? groupActions() : itemActions()
  }

  func iconEntries(for group: ItemGroup) -> [PickerEntry] {
    Self.icons.map { icon in
      PickerEntry(title: L10n.text("icon.\(icon)"), icon: icon, isCurrent: icon == group.icon) { [weak self] in self?.setIcon(icon, of: group) }
    }
  }

  private func action(_ key: String, _ shortcut: String?, _ command: Command) -> PickerEntry {
    PickerEntry(title: L10n.text(key), shortcut: shortcut) { [weak self] in self?.perform(command) }
  }

  private func itemActions() -> [PickerEntry] {
    var entries: [PickerEntry] = []
    if let row = selectedRow {
      let isImage = row.image != nil
      entries.append(action("item.use", "⏎", .use(plainText: false)))
      if !isImage { entries.append(action("action.usePlain", "⇧⏎", .use(plainText: true))) }
      entries.append(action("action.copyKeepOpen", "⌘C", .copyKeepingOpen))
      if row.isRegistered, !hasMultipleSelection {
        entries.append(action("action.editName", "⌘E", .editName))
        if !isImage { entries.append(action("action.editBody", nil, .editBody)) }
      }
      entries.append(action(row.isRegistered ? "action.pickGroup" : "action.register", "⌘G", .pickGroup))
      if canReorder, !hasMultipleSelection {
        entries += [action("action.moveUp", "⌥⌘↑", .moveUp), action("action.moveDown", "⌥⌘↓", .moveDown)]
      }
      entries.append(action("action.delete", "⌘⌫", .deleteSelection))
    }
    if rows.count > 1 {
      entries += [action("action.selectAll", "⌘A", .selectAll), action("action.toggleSelection", "⌥⏎", .toggleSelection)]
    }
    entries += [action("action.newItem", "⌘N", .newItem), action("action.newGroup", "⇧⌘N", .newGroup)]
    if scope != .history { entries.append(action("action.cycleSort", "⇧⌘S", .cycleSort)) }
    entries += [
      action("action.removeLatest", "⌥⌘⌫", .removeLatestHistory),
      PickerEntry(title: L10n.text(isRecordingPaused() ? "action.resume" : "menu.pause")) { [weak self] in self?.onTogglePause() },
      action("action.settings", "⌘,", .openSettings),
      PickerEntry(title: L10n.text("settings.import")) { [weak self] in self?.onImport() },
    ]
    if !canReadClipboard() {
      entries.append(PickerEntry(title: L10n.text("history.openSettings")) { [weak self] in self?.onOpenPrivacySettings() })
    }
    return entries
  }

  private func groupActions() -> [PickerEntry] {
    let newGroup = action("action.newGroup", "⇧⌘N", .newGroup)
    guard let group = selectedGroup else { return [newGroup] }
    return [
      action("action.renameGroup", "⏎", .editName),
      PickerEntry(title: L10n.text("action.groupIcon")) { [weak self] in
        guard let self else { return }
        onShowPicker(iconEntries(for: group), nil)
      },
      action("action.moveUp", "⌥⌘↑", .moveUp),
      action("action.moveDown", "⌥⌘↓", .moveDown),
      action("action.deleteGroup", "⌘⌫", .deleteSelection),
      newGroup,
    ]
  }
}
