import AppKit
import CopemaneCore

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
  /// 元に戻すためにメモリに持つ画像の合計の上限
  var undoImageBytes = 100_000_000

  private enum Undo {
    case items([Item]), group(DeletedGroup)

    var imageBytes: Int {
      switch self {
      case .items(let items): items.reduce(0) { $0 + $1.keptImageBytes }
      case .group: 0
      }
    }
  }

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
  /// 2 つ目は、絞り込みの欄に薄く出す文。
  var onShowPicker: ([PickerEntry], String?) -> Void = { _, _ in }

  // 画面とアプリから受け取る値
  var firstVisibleRow: () -> Int = { 0 }
  var canReadClipboard: () -> Bool = { true }
  /// まだ検知していないコピーを、履歴に載せる。
  var checkClipboard: () -> Void = {}
  var isRecordingPaused: () -> Bool = { false }
  var historyLimit: () -> Int = { .max }
  var historyImageBytes: () -> Int = { .max }
  var onTogglePause: () -> Void = {}
  /// 項目をクリップボードにコピーできたときの処理
  var onCopy: () -> Void = {}
  /// 欄に見えている文字を、draftName と draftBody に入れる。
  var readDraft: () -> Void = {}

  private(set) var groups: [ItemGroup] = []
  private(set) var rows: [ItemRow] = []
  private(set) var scope = ListScope.all
  private(set) var query = ""
  private(set) var sortMode = SortMode.manual
  /// 選択の代表の行。代入すると、選択は 1 件だけになる。
  private(set) var selectedID: Int64? {
    didSet {
      selectedIDs = Set([selectedID].compactMap(\.self))
      anchorID = selectedID
      cursorID = selectedID
    }
  }
  private(set) var selectedIDs: Set<Int64> = []
  /// 矢印で動かす位置。選択に入っていないこともある。
  private(set) var cursorID: Int64?
  /// 範囲で選ぶときの起点。
  private var anchorID: Int64?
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

  /// グループの見出しの要否
  func startsSection(at index: Int) -> Bool {
    scope == .all && !groups.isEmpty && (index == 0 || rows[index - 1].groupID != rows[index].groupID)
  }

  var scopes: [ListScope] {
    [.all] + groups.map { .group($0.id) } + [.group(ItemGroup.ungroupedID), .history]
  }

  var selectedIndex: Int? { rows.firstIndex { $0.id == selectedID } }
  var selectedRow: ItemRow? { selectedIndex.map { rows[$0] } }
  /// 選んだ全部の行を、一覧の上からの順に返す。
  var selectedRows: [ItemRow] { rows.filter { selectedIDs.contains($0.id) } }
  var hasMultipleSelection: Bool { selectedIDs.count > 1 }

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
    if let image = row.image { return spokenLabel(for: row, image) }
    let parts = [row.isRegistered ? "" : L10n.text("scope.unregistered"), row.name, row.preview]
    return parts.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  /// 名前が大きさと同じなら、読み上げは 1 回にする。
  private func spokenLabel(for row: ItemRow, _ image: ItemImage) -> String {
    [
      row.isRegistered ? "" : L10n.text("scope.unregistered"), row.name == image.sizeText ? "" : row.name,
      L10n.text("item.image.spoken", image.width, image.height), image.byteText,
    ].filter { !$0.isEmpty }.joined(separator: ", ")
  }

  func thumbnail(of id: Int64) -> Data? { try? store.thumbnail(id) }

  // MARK: - 読み直し

  func resetForOpening() {
    guard finishEditing() else { return }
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
    let kept = selectedRows.map(\.id)
    if selectedIndex == nil {
      setSelection(Set(kept), cursor: kept.first ?? rows.first?.id)
    } else {
      selectedIDs = Set(kept)
    }
    if cursorIndex == nil { cursorID = selectedID }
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
    guard rowID != selectedID || rowID != cursorID || hasMultipleSelection else { return }
    if hasMultipleSelection { clearStatus() }
    selectedID = rowID
    onSelectionChange()
  }

  func select(rowIDs: Set<Int64>, cursor: Int64) {
    guard rowIDs != selectedIDs || cursor != cursorID else { return }
    let anchor = rows.firstIndex { $0.id == anchorID }, end = rows.firstIndex { $0.id == cursor }
    let range = if let anchor, let end { Set(rows[min(anchor, end)...max(anchor, end)].map(\.id)) } else { Set<Int64>() }
    let start = range == rowIDs ? anchorID : cursor
    setSelection(rowIDs, cursor: rowIDs.contains(cursor) ? cursor : rows.first { rowIDs.contains($0.id) }?.id)
    cursorID = cursor
    anchorID = start
    selectionDidGrow()
  }

  /// 複数を選んだら、⌘⌫ と ⌘A を項目に効かせる。
  private func selectionDidGrow() {
    clearStatus()
    if hasMultipleSelection { focus = .items }
    onSelectionChange()
  }

  private func setSelection(_ ids: Set<Int64>, cursor: Int64?) {
    selectedID = cursor
    selectedIDs.formUnion(ids)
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
    case .extendNext: extendSelection(by: 1)
    case .extendPrevious: extendSelection(by: -1)
    case .selectAll: if let selectedID { select(rowIDs: Set(rows.map(\.id)), cursor: selectedID) }
    case .collapseSelection: select(rowID: cursorID)
    case .cursorNext: moveCursorOnly(by: 1)
    case .cursorPrevious: moveCursorOnly(by: -1)
    case .toggleSelection: toggleSelection()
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
    case .pickGroup: if !selectedRows.isEmpty { onShowPicker(groupEntries(), hasMultipleSelection ? L10n.text("picker.moveMany", selectedIDs.count) : nil) }
    case .showActions: onShowPicker(actionListEntries(), nil)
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
    let index = min(max((cursorIndex ?? 0) + offset, 0), rows.count - 1)
    select(rowID: rows[index].id)
  }

  private var cursorIndex: Int? { rows.firstIndex { $0.id == cursorID } }

  private func moveCursorOnly(by offset: Int) {
    guard let index = cursorIndex, rows.indices.contains(index + offset) else { return }
    cursorID = rows[index + offset].id
    anchorID = cursorID
    focus = .items
    onSelectionChange()
  }

  private func toggleSelection() {
    guard let cursorID, selectedIDs != [cursorID] else { return }
    select(rowIDs: selectedIDs.symmetricDifference([cursorID]), cursor: cursorID)
  }

  private func extendSelection(by offset: Int) {
    guard let index = cursorIndex, rows.indices.contains(index + offset) else { return }
    let cursor = index + offset
    let anchor = rows.firstIndex { $0.id == anchorID } ?? index
    select(rowIDs: Set(rows[min(anchor, cursor)...max(anchor, cursor)].map(\.id)), cursor: rows[cursor].id)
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
    perform(.use)
  }

  private func copySelection() -> Bool {
    let ids = selectedRows.map(\.id)
    guard !ids.isEmpty else { return false }
    let hasImage = selectedRows.contains { $0.image != nil }
    if hasImage, hasMultipleSelection {
      showError("status.imagesOneByOne")
      return false
    }
    let isCopied = attempt {
      if hasImage {
        guard let png = try store.imageData(ids[0]) else { throw StoreError.notFound }
        writer.write(png: png, to: pasteboard)
      } else {
        writer.write(Self.joined(try store.items(ids).map(\.body)), to: pasteboard)
      }
      // クリップボードには載せ終えているため、使った回数の保存に失敗しても成功とする。
      try? store.countUse(ids)
    }
    if isCopied { onCopy() }
    return isCopied
  }

  /// 改行でつなぐ。改行で終わる中身の後には、改行を重ねない。
  private static func joined(_ bodies: [String]) -> String {
    bodies.dropFirst().reduce(into: bodies.first ?? "") { text, body in
      if text.last?.isNewline != true { text += "\n" }
      text += body
    }
  }

  // MARK: - 項目の編集

  private func beginEditing(_ field: Field) {
    guard finishEditing(), let row = selectedRow else { return }
    guard !hasMultipleSelection else { return showError("status.oneOnly") }
    guard row.isRegistered else { return showError("status.historyReadOnly") }
    attempt {
      guard let item = try store.item(row.id) else { throw StoreError.notFound }
      guard item.body.utf16.count <= Self.longestEditableBody else { return showError("status.tooLongToEdit") }
      draftName = item.name
      draftBody = item.body
      clearStatus()
      editing = .item(item.id, item.image == nil ? field : .name)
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

  /// 編集中の画像の行
  var editingImageRow: ItemRow? {
    guard case .item(let id?, _) = editing else { return nil }
    return rows.first { $0.id == id && $0.image != nil }
  }

  func switchEditField() {
    guard case .item(let id, let field) = editing, editingImageRow == nil else { return }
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
    let isAddingItem = if case .item(nil, _) = editing { !(draftName + draftBody).allSatisfy(\.isWhitespace) } else { false }
    commitDraft()
    // 追加した項目が選ばれているため、続けて押す ⌘⌫ などをグループではなく項目に効かせる。
    if isAddingItem, editing == nil, focus == .groups { focus = .items }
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
    let ids = selectedRows.map(\.id)
    guard !ids.isEmpty, attempt({ remember(.items(try store.delete(ids))) }) else { return }
    selectNeighbor(of: ids)
    show(ids.count == 1 ? L10n.text("status.deleted") : L10n.text("status.deletedMany", ids.count))
  }

  func moveSelection(to groupID: Int64) { move(rowIDs: selectedRows.map(\.id), to: groupID) }

  func move(rowIDs: [Int64], to groupID: Int64) {
    let moving = rows.filter { rowIDs.contains($0.id) && $0.groupID != groupID }
    let ids = moving.map(\.id)
    // 超えた分は次のコピーで消えるため、移さない。
    if groupID == ItemGroup.unregisteredID {
      let limit = historyLimit()
      let imageBytes = historyImageBytes()
      if ids.count > limit { return showError("status.historyLimit", limit) }
      if moving.compactMap(\.image?.byteCount).reduce(0, +) > imageBytes { return showError("status.historyImageLimit", imageBytes / 1_000_000) }
    }
    guard !ids.isEmpty, attempt({ remember(.items(try store.move(ids, to: groupID, now: .now))) }) else { return }
    let staysVisible = scope == .all && groupID != ItemGroup.unregisteredID
    if staysVisible { reload() } else { selectNeighbor(of: ids) }
    let target = name(of: groupID == ItemGroup.unregisteredID ? .history : .group(groupID))
    show(ids.count == 1 ? L10n.text("status.moved", target) : L10n.text("status.movedMany", ids.count, target))
  }

  private func undo() {
    guard let last = undoStack.last else { return show(L10n.text("status.nothingToUndo")) }
    let done = attempt {
      switch last {
      case .items(let items):
        try store.restore(items)
        setSelection(Set(items.map(\.id)), cursor: items.first?.id)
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
    while undoStack.count > 1, undoStack.count > Self.undoLimit || undoStack.reduce(0, { $0 + $1.imageBytes }) > undoImageBytes {
      undoStack.removeFirst()
    }
    undoesItemsFirst = true
  }

  /// 控えから戻すと項目の番号が変わるため、前の操作は戻せない。
  func forgetUndo() {
    undoStack = []
    undoesItemsFirst = false
  }

  /// 消えた行の次の行を選ぶ。無ければ前の行を選ぶ。
  private func selectNeighbor(of ids: [Int64]) {
    let last = rows.lastIndex { ids.contains($0.id) } ?? 0
    let isLeft = { (row: ItemRow) in !ids.contains(row.id) }
    let next = rows[last...].first(where: isLeft) ?? rows[..<last].last(where: isLeft)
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
    guard !hasMultipleSelection else { return showError("status.oneOnly") }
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

  private func showError(_ key: String, _ number: Int? = nil) {
    status = Status(text: number.map { L10n.text(key, $0) } ?? L10n.text(key), isError: true)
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
      // 操作の対象がすでに削除されていた場合に、一覧から消す。
      reload()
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
    case .fixedGroup, .notFound, .missingImage, nil: showError(editing == nil ? "status.failed" : "status.saveFailed")
    }
  }
}
