import AppKit
import HikidashiCore

/// 窓の状態と操作。見た目の部品を持たない。
@MainActor
final class MainModel {
  enum Field { case name, body }

  /// 編集している対象。番号が nil なら、新しく作っている途中。
  enum Editing: Equatable {
    case item(Int64?, Field)
    case group(Int64?)
  }

  enum EmptyState: Equatable {
    case nothingSaved, emptyGroup, emptyHistory, noClipboardAccess, paused, noResults(String)
  }

  struct Status: Equatable {
    var text: String
    var isError = false
  }

  static let defaultGroupIcon = "folder"
  /// 一覧の中の欄で直せる長さ。これより長いと、1 文字打つたびに待たせる。
  static let longestEditableBody = 200_000
  private static let undoLimit = 50

  private enum Undo { case item(Item), group(DeletedGroup) }

  // 画面への通知
  var onReload: () -> Void = {}
  var onSelectionChange: () -> Void = {}
  var onEditingChange: () -> Void = {}
  var onStatusChange: () -> Void = {}
  var onFocusChange: () -> Void = {}

  // 窓や別の画面への依頼
  var onClose: () -> Void = {}
  var onOpenSettings: () -> Void = {}
  var onQuit: () -> Void = {}
  var onOpenPrivacySettings: () -> Void = {}
  var onImport: () -> Void = {}
  var onShowPicker: ([PickerEntry]) -> Void = { _ in }

  // 画面とアプリから受け取る値
  var firstVisibleRow: () -> Int = { 0 }
  var canReadClipboard: () -> Bool = { true }
  /// まだ検知していないコピーを、履歴に載せる。
  var checkClipboard: () -> Void = {}
  var isRecordingPaused: () -> Bool = { false }
  var onTogglePause: () -> Void = {}
  /// 欄に見えている文字を、draftName と draftBody に入れる。
  var readDraft: () -> Void = {}

  private(set) var groups: [ItemGroup] = []
  private(set) var rows: [ItemRow] = []
  private(set) var scope = ListScope.all
  private(set) var query = ""
  private(set) var sortMode = SortMode.manual
  private(set) var selectedID: Int64?
  private(set) var editing: Editing?
  private(set) var status: Status?
  var focus = Focus.search {
    didSet { if focus != oldValue { onFocusChange() } }
  }
  var draftName = ""
  var draftBody = ""

  private let store: Store
  private let writer: ClipboardWriter
  private let pasteboard: NSPasteboard
  private var undoStack: [Undo] = []
  /// 検索の文字を最後に変えた後で、元に戻せる操作（削除か移動）をしたか。
  private(set) var undoesItemsFirst = false
  private var lastFailure: (any Error)?

  init(store: Store, writer: ClipboardWriter, pasteboard: NSPasteboard) {
    self.store = store
    self.writer = writer
    self.pasteboard = pasteboard
  }

  // MARK: - 画面が読む値

  var scopes: [ListScope] {
    [.all] + groups.map { .group($0.id) } + [.group(ItemGroup.ungroupedID), .history]
  }

  var selectedIndex: Int? { rows.firstIndex { $0.id == selectedID } }
  var selectedRow: ItemRow? { selectedIndex.map { rows[$0] } }

  /// 自分で作ったグループを開いていれば、開いているグループを返す。
  var selectedGroup: ItemGroup? {
    guard case .group(let id) = scope else { return nil }
    return groups.first { $0.id == id }
  }

  var canReorder: Bool {
    guard case .group = scope else { return false }
    return sortMode == .manual && query.isEmpty
  }

  var emptyState: EmptyState? {
    if case .item(nil, _) = editing { return nil }
    guard rows.isEmpty else { return nil }
    if !query.isEmpty { return .noResults(query) }
    switch scope {
    case .all: return .nothingSaved
    case .group: return .emptyGroup
    case .history: return isRecordingPaused() ? .paused : canReadClipboard() ? .emptyHistory : .noClipboardAccess
    }
  }

  /// 履歴を開いているのに、コピーを記録できていない理由。
  var recordingNotice: String? {
    guard scope == .history else { return nil }
    if isRecordingPaused() { return L10n.text("history.paused") }
    return canReadClipboard() ? nil : L10n.text("history.noAccess")
  }

  func name(of scope: ListScope) -> String {
    switch scope {
    case .all: L10n.text("scope.all")
    case .history: L10n.text("scope.history")
    case .group(let id): groups.first { $0.id == id }?.name ?? L10n.text("scope.ungrouped")
    }
  }

  func spokenLabel(for row: ItemRow) -> String {
    let parts = [row.isRegistered ? "" : L10n.text("scope.unregistered"), row.name, row.preview]
    return parts.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  // MARK: - 読み直し

  func resetForOpening() {
    guard finishEditing() else { return }
    scope = .all
    query = ""
    focus = .search
    status = nil
    selectedID = nil
    reload()
  }

  /// 編集中は欄の文字を守るため、終わるまで読み直さない。
  func reload() {
    guard editing == nil else { return }
    do {
      groups = try store.groups()
      if case .group(let id) = scope, id != ItemGroup.ungroupedID, !groups.contains(where: { $0.id == id }) { scope = .all }
      sortMode = try store.sortMode(scope)
      rows = try store.rows(in: scope, query: query)
    } catch {
      report(error)
    }
    if selectedIndex == nil { selectedID = rows.first?.id }
    onReload()
  }

  func select(scope: ListScope) {
    clearStatus()
    guard finishEditing() else { return }
    self.scope = scope
    selectedID = nil
    reload()
  }

  func select(rowID: Int64?) {
    guard rowID != selectedID else { return }
    selectedID = rowID
    onSelectionChange()
  }

  func setQuery(_ query: String) {
    guard query != self.query, finishEditing() else { return }
    self.query = query
    undoesItemsFirst = false
    selectedID = nil
    reload()
  }

  // MARK: - 操作

  func perform(_ command: Command) {
    switch command {
    case .selectNext: moveCursor(by: 1)
    case .selectPrevious: moveCursor(by: -1)
    case .nextScope: moveScope(by: 1)
    case .previousScope: moveScope(by: -1)
    case .use:
      if case .noResults = emptyState, scope != .all { select(scope: .all) } else if copySelection() { onClose() }
    case .useNth(let number): useVisibleRow(number)
    case .copyKeepingOpen: if copySelection() { show(L10n.text("status.copied")) }
    case .editName: focus == .groups ? beginRenamingGroup() : beginEditing(.name)
    case .editBody: beginEditing(.body)
    case .newItem: beginNewItem()
    case .deleteSelection: focus == .groups ? deleteSelectedGroup() : deleteSelection()
    case .undo: undo()
    case .moveUp: focus == .groups ? moveGroup(by: -1) : moveItem(by: -1)
    case .moveDown: focus == .groups ? moveGroup(by: 1) : moveItem(by: 1)
    case .commitEdit: commitEdit()
    case .cancelEdit: endEditing()
    case .switchEditField: switchEditField()
    case .newGroup: beginNewGroup()
    case .pickGroup: if selectedRow != nil { onShowPicker(groupEntries()) }
    case .showActions: onShowPicker(actionEntries())
    case .cycleSort: cycleSort()
    case .openSettings: onOpenSettings()
    case .removeLatestHistory: removeLatestHistory()
    case .close: onClose()
    case .quit: onQuit()
    case .focusNext, .focusPrevious, .insertNewline: break
    }
  }

  // MARK: - 選ぶ・載せる

  private func moveCursor(by offset: Int) {
    guard !rows.isEmpty else { return }
    let index = min(max((selectedIndex ?? 0) + offset, 0), rows.count - 1)
    select(rowID: rows[index].id)
  }

  private func moveScope(by offset: Int) {
    let index = (scopes.firstIndex(of: scope) ?? 0) + offset
    guard scopes.indices.contains(index) else { return }
    select(scope: scopes[index])
  }

  private func useVisibleRow(_ number: Int) {
    let index = firstVisibleRow() + number - 1
    guard rows.indices.contains(index) else { return }
    select(rowID: rows[index].id)
    perform(.use(plainText: false))
  }

  private func copySelection() -> Bool {
    guard let id = selectedRow?.id else { return false }
    return attempt {
      guard let item = try store.item(id) else { throw StoreError.notFound }
      writer.write(item.body, to: pasteboard)
      // クリップボードには載せ終えているため、使った回数の保存に失敗しても成功とする。
      try? store.countUse(id)
    }
  }

  // MARK: - 項目の編集

  private func beginEditing(_ field: Field) {
    guard finishEditing(), let row = selectedRow else { return }
    guard row.isRegistered else { return showError("status.historyReadOnly") }
    attempt {
      guard let item = try store.item(row.id) else { throw StoreError.notFound }
      guard item.body.utf16.count <= Self.longestEditableBody else { return showError("status.tooLongToEdit") }
      draftName = item.name
      draftBody = item.body
      clearStatus()
      editing = .item(item.id, field)
      onEditingChange()
    }
  }

  private func beginNewItem() {
    clearStatus()
    guard finishEditing() else { return }
    query = ""
    if scope == .history { scope = .all }
    reload()
    draftName = ""
    draftBody = ""
    editing = .item(nil, .name)
    onEditingChange()
  }

  func switchEditField() {
    guard case .item(let id, let field) = editing else { return }
    editing = .item(id, field == .name ? .body : .name)
    onEditingChange()
  }

  /// クリックで欄を移ったときに、編集中の欄を合わせる。
  func editingFieldDidFocus(_ field: Field) {
    guard case .item(let id, _) = editing else { return }
    editing = .item(id, field)
  }

  func commitEdit() {
    readDraft()
    commitDraft()
  }

  private func commitDraft() {
    switch editing {
    case .item(let id, _): commitItem(id)
    case .group(let id): commitGroup(id)
    case nil: break
    }
  }

  private func commitItem(_ id: Int64?) {
    if id == nil, (draftName + draftBody).allSatisfy(\.isWhitespace) { return endEditing() }
    let saved = attempt {
      if let id {
        try store.updateItem(id, name: draftName, body: draftBody)
      } else {
        let groupID = if case .group(let id) = scope { id } else { ItemGroup.ungroupedID }
        selectedID = try store.addItem(name: draftName, body: draftBody, to: groupID).id
      }
    }
    guard saved else { return }
    endEditing()
    show(L10n.text("status.saved"))
  }

  private func endEditing() {
    guard editing != nil else { return }
    editing = nil
    clearStatus()
    onEditingChange()
    reload()
  }

  /// ほかの操作に移る前に編集を終える。空の中身や重なるグループ名のように保存できない入力は捨てる。
  /// 保存そのものに失敗したら、内容を欄に残して false を返す。
  @discardableResult
  func finishEditing() -> Bool {
    guard editing != nil else { return true }
    readDraft()
    // 中身だけが空なら、元の中身を残して名前を保存する。
    if case .item(let id?, _) = editing, draftBody.allSatisfy(\.isWhitespace), let item = try? store.item(id) { draftBody = item.body }
    lastFailure = nil
    commitDraft()
    guard editing != nil else { return true }
    guard let failure = lastFailure, isInvalidInput(failure) else { return false }
    endEditing()
    // 名前を入れていたときだけ、捨てたことを知らせる。
    if !draftName.allSatisfy(\.isWhitespace) { report(failure) }
    return true
  }

  /// もう一度保存しても通らない入力か。
  private func isInvalidInput(_ error: (any Error)?) -> Bool {
    switch error as? StoreError {
    case .emptyBody, .emptyGroupName, .duplicateGroupName: true
    default: false
    }
  }

  // MARK: - 削除・移動・元に戻す

  private func deleteSelection() {
    guard let index = selectedIndex else { return }
    let done = attempt { remember(.item(try store.delete(rows[index].id))) }
    guard done else { return }
    selectNeighbor(of: index)
    show(L10n.text("status.deleted"))
  }

  func moveSelection(to groupID: Int64) {
    guard let index = selectedIndex else { return }
    move(rowID: rows[index].id, to: groupID)
  }

  func move(rowID: Int64, to groupID: Int64) {
    guard let index = rows.firstIndex(where: { $0.id == rowID }), rows[index].groupID != groupID else { return }
    let done = attempt {
      guard let item = try store.item(rowID) else { throw StoreError.notFound }
      try store.move(rowID, to: groupID, now: .now)
      remember(.item(item))
    }
    guard done else { return }
    let staysVisible = scope == .all && groupID != ItemGroup.unregisteredID
    if staysVisible { reload() } else { selectNeighbor(of: index) }
    let target = groupID == ItemGroup.unregisteredID ? ListScope.history : .group(groupID)
    show(L10n.text("status.moved", name(of: target)))
  }

  private func undo() {
    guard let last = undoStack.last else { return show(L10n.text("status.nothingToUndo")) }
    let done = attempt {
      switch last {
      case .item(let item):
        try store.restore(item)
        selectedID = item.id
      case .group(let deleted):
        try store.restoreGroup(deleted)
        scope = .group(deleted.group.id)
        selectedID = nil
      }
    }
    guard done else { return }
    undoStack.removeLast()
    reload()
    show(L10n.text("status.undone"))
  }

  private func remember(_ operation: Undo) {
    undoStack.append(operation)
    if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
    undoesItemsFirst = true
  }

  /// 控えから戻すと項目の番号が変わるため、前の操作は戻せない。
  func forgetUndo() {
    undoStack = []
    undoesItemsFirst = false
  }

  private func selectNeighbor(of index: Int) {
    let next = rows.indices.contains(index + 1) ? rows[index + 1] : index > 0 ? rows[index - 1] : nil
    selectedID = next?.id
    reload()
  }

  private func removeLatestHistory() {
    checkClipboard()
    var removed: Item?
    guard attempt({ removed = try HistoryRecorder(store: store).removeLatest() }) else { return }
    reload()
    show(L10n.text(removed == nil ? "status.noHistory" : "status.latestRemoved"))
  }

  // MARK: - 並べ替え

  private func cycleSort() {
    let modes = SortMode.allCases
    let next = ((modes.firstIndex(of: sortMode) ?? 0) + 1) % modes.count
    setSortMode(modes[next])
  }

  func setSortMode(_ mode: SortMode) {
    guard scope != .history else { return }
    attempt { try store.setSortMode(mode, for: scope) }
    reload()
  }

  private func moveItem(by offset: Int) {
    guard let index = selectedIndex else { return }
    guard canReorder else { return showError("status.manualOnly") }
    guard rows.indices.contains(index + offset) else { return }
    moveItem(rows[index].id, toRow: offset > 0 ? index + 2 : index - 1)
  }

  /// row 番目の行の前へ動かす。
  func moveItem(_ id: Int64, toRow row: Int) {
    guard canReorder else { return showError("status.manualOnly") }
    attempt { try store.reorder(id, before: rows.indices.contains(row) ? rows[row].id : nil) }
    selectedID = id
    reload()
  }

  // MARK: - グループ

  private func beginNewGroup() {
    clearStatus()
    guard finishEditing() else { return }
    draftName = ""
    editing = .group(nil)
    onEditingChange()
  }

  func beginRenamingGroup() {
    if status?.isError != true { clearStatus() }
    guard finishEditing(), let group = selectedGroup else { return }
    draftName = group.name
    editing = .group(group.id)
    onEditingChange()
  }

  private func commitGroup(_ id: Int64?) {
    if id == nil, draftName.allSatisfy(\.isWhitespace) { return endEditing() }
    let saved = attempt {
      if let id {
        try store.renameGroup(id, draftName)
      } else {
        scope = .group(try store.addGroup(name: draftName, icon: Self.defaultGroupIcon).id)
        query = ""
        selectedID = nil
      }
    }
    if saved { endEditing() }
  }

  private func deleteSelectedGroup() {
    guard let group = selectedGroup, attempt({ remember(.group(try store.deleteGroup(group.id))) }) else { return }
    select(scope: .group(ItemGroup.ungroupedID))
    show(L10n.text("group.delete.done", group.name))
  }

  func setIcon(_ icon: String, of group: ItemGroup) {
    attempt { try store.setGroupIcon(group.id, icon) }
    reload()
  }

  private func moveGroup(by offset: Int) {
    guard let group = selectedGroup, let index = groups.firstIndex(of: group), groups.indices.contains(index + offset) else { return }
    moveGroup(group.id, toRow: offset > 0 ? index + 2 : index - 1)
  }

  func moveGroup(_ id: Int64, toRow row: Int) {
    attempt { try store.reorderGroup(id, before: groups.indices.contains(row) ? groups[row].id : nil) }
    reload()
  }

  // MARK: - 下部の知らせ

  func show(_ text: String) {
    status = Status(text: text)
    onStatusChange()
  }

  private func showError(_ key: String) {
    status = Status(text: L10n.text(key), isError: true)
    onStatusChange()
  }

  private func clearStatus() {
    guard status != nil else { return }
    status = nil
    onStatusChange()
  }

  @discardableResult
  private func attempt(_ work: () throws -> Void) -> Bool {
    do {
      try work()
      return true
    } catch {
      lastFailure = error
      report(error)
      return false
    }
  }

  private func report(_ error: any Error) {
    switch error as? StoreError {
    case .emptyBody: showError("status.emptyBody")
    case .emptyGroupName: showError("status.groupNameEmpty")
    case .duplicateGroupName: showError("status.groupNameTaken")
    case .unregisteredItem: showError("status.historyReadOnly")
    case .fixedGroup, .notFound, nil: showError("status.saveFailed")
    }
  }
}
