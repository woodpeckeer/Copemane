import AppKit
import CopemaneCore
import Testing
@testable import Copemane

@MainActor
@Suite struct MainViewControllerTests {
  let pasteboard = NSPasteboard.withUniqueName()
  let store: Store
  let model: MainModel
  let panel: PanelController
  let mail: ItemGroup
  var controller: MainViewController { panel.controller }

  init() throws {
    store = try Store.inMemory()
    mail = try store.addGroup(name: "メール", icon: "envelope")
    _ = try store.addItem(name: "名前", body: "中身", to: mail.id)
    _ = try store.addItem(name: "", body: "履歴の文字", to: ItemGroup.unregisteredID)
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: pasteboard)
    panel = PanelController(model: model, defaults: MemoryDefaults())
    model.resetForOpening()
    controller.view.layoutSubtreeIfNeeded()
  }

  /// 最初の項目の行。「すべて」では見出しの下になる。
  private var firstRow: Int { model.scope == .all ? 1 : 0 }

  private func cell() throws -> ItemCell {
    try #require(controller.items.table.view(atColumn: 0, row: firstRow, makeIfNecessary: true) as? ItemCell)
  }
  private func click(x: CGFloat) throws {
    let cell = try cell()
    cell.layoutSubtreeIfNeeded()
    controller.items.handleClick(row: firstRow, at: controller.items.table.convert(NSPoint(x: x, y: cell.bounds.midY), from: cell))
  }
  private func doubleClick(x: CGFloat) throws {
    try click(x: x)
    controller.items.handleDoubleClick()
  }
  private func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> Bool {
    controller.handle(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
  }

  @Test func singleClickOnNameOrBodyOnlySelects() throws {
    let ids = try addThree()
    let bodyX = try cell().leading + ItemCell.nameWidth(in: cell().bounds.width) + 20
    for x in [try cell().leading + 5, bodyX] {
      model.select(rowID: ids[1])
      try click(x: x)
      #expect(model.editing == nil)
      #expect(model.selectedIDs == [ids[0]])
    }
  }

  @Test func singleClickMakesTheKeysWorkOnTheItems() throws {
    model.focus = .groups
    try click(x: cell().leading + 5)
    #expect(model.focus == .items)
    model.focus = .search
    try click(x: cell().leading + 5)
    #expect(model.focus == .search)
  }

  @Test func doubleClickOnNameOrBodyStartsEditing() throws {
    try doubleClick(x: cell().leading + 5)
    #expect(model.editing == .item(model.rows[0].id, .name))
    model.perform(.cancelEdit)
    let width = try cell().bounds.width
    try doubleClick(x: cell().leading + ItemCell.nameWidth(in: width) + 20)
    #expect(model.editing == .item(model.rows[0].id, .body))
  }

  /// 開いていた編集の欄が閉じて行がずれると、2 回目は別の行に当たる。
  @Test func doubleClickEditsTheRowOfTheFirstClickAfterTheRowsMove() throws {
    let ids = try addThree()
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    controller.view.layoutSubtreeIfNeeded()
    let table = controller.items.table
    let cell = try #require(table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? ItemCell)
    cell.layoutSubtreeIfNeeded()
    controller.items.handleClick(row: 1, at: table.convert(NSPoint(x: cell.leading + 5, y: cell.bounds.midY), from: cell))
    table.selectRowIndexes([2], byExtendingSelection: false)
    controller.items.handleDoubleClick()
    #expect(try store.item(ids[0])?.name == "直した名前")
    #expect(model.editing == .item(ids[1], .name))
  }

  @Test func doubleClickKeepsTheEditThatCannotBeSaved() throws {
    let ids = try addThree()
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = ""
    controller.items.editor.bodyView.string = ""
    controller.view.layoutSubtreeIfNeeded()
    let table = controller.items.table
    controller.items.handleClick(row: 1, at: NSPoint(x: 60, y: table.rect(ofRow: 1).midY))
    controller.items.handleDoubleClick()
    #expect(model.editing == .item(ids[0], .name))
  }

  @Test func doubleClickInTheMultipleSelectionEditsTheClickedOne() throws {
    let ids = try addThree()
    model.perform(.selectAll)
    try doubleClick(x: cell().leading + 5)
    #expect(model.selectedIDs == [ids[0]])
    #expect(model.editing == .item(ids[0], .name))
  }

  @Test func headingsAreSkippedByNumbersAndSelection() throws {
    _ = try store.addItem(name: "", body: "分類なし", to: ItemGroup.ungroupedID)
    model.reload()
    let table = controller.items.table
    #expect(table.numberOfRows == 4)
    #expect(table.view(atColumn: 0, row: 0, makeIfNecessary: true) is ItemCell == false)
    #expect((table.view(atColumn: 0, row: 3, makeIfNecessary: true) as? ItemCell)?.number == 2)
    #expect(controller.items.tableView(table, selectionIndexesForProposedSelection: IndexSet(0...3)) == [1, 3])
    model.perform(.selectAll)
    #expect(table.selectedRowIndexes == [1, 3])
    #expect(controller.statusLabel.stringValue == L10n.text("hint.many", 2))
  }

  @Test func theAddButtonIsSpokenAsNewItem() throws {
    func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    let button = try #require(descendants(controller.view).first { ($0 as? NSButton)?.toolTip == L10n.text("action.newItem") })
    // 読み上げられるのはボタンではなく内部の NSButtonCell のため、VoiceOver がたどる要素から読む。
    let elements = NSAccessibility.unignoredChildren(from: [button]).compactMap { $0 as? any NSAccessibilityProtocol }
    let spoken = elements.compactMap { $0.accessibilityLabel() ?? $0.accessibilityTitle() }.joined(separator: " ")
    #expect(spoken == L10n.text("action.newItem"))
  }

  // MARK: - 複数の選択とマウス

  private func addThree() throws -> [Int64] {
    for name in ["二", "三"] { _ = try store.addItem(name: name, body: name, to: mail.id) }
    model.select(scope: .group(mail.id))
    controller.view.layoutSubtreeIfNeeded()
    return model.rows.map(\.id)
  }

  @Test func rightClickAfterAddingAnItemSelectsTheClickedOne() throws {
    let ids = try addThree()
    model.perform(.newItem)
    controller.items.editor.bodyView.string = "新しい項目"
    let row = try #require(controller.items.tableRow(for: ids[1]))
    _ = controller.items.table.menuEntries(row)
    #expect(model.selectedID == ids[1])
    #expect(model.rows.count == 4)
  }

  @Test func rightClickKeepsTheSelectionItIsIn() throws {
    let ids = try addThree()
    model.perform(.extendNext)
    _ = controller.items.table.menuEntries(1)
    #expect(model.selectedIDs == Set(ids[0...1]))
    _ = controller.items.table.menuEntries(2)
    #expect(model.selectedIDs == [ids[2]])
  }

  @Test func rowsSelectedInTheTableReachTheModel() throws {
    let ids = try addThree()
    #expect(model.focus == .search)
    controller.items.table.selectRowIndexes([0, 2], byExtendingSelection: false)
    #expect(model.selectedIDs == [ids[0], ids[2]])
    #expect(model.focus == .items)
    #expect(controller.items.table.selectedRowIndexes == [0, 2])
  }

  @Test(arguments: [NSEvent.ModifierFlags.command, .shift])
  func modifiedClickSavesTheEditFirst(_ flags: NSEvent.ModifierFlags) throws {
    let ids = try addThree()
    let table = controller.items.table
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    controller.view.layoutSubtreeIfNeeded()
    let rect = table.rect(ofRow: 2)
    table.mouseDown(with: try #require(NSEvent.mouseEvent(
      with: .leftMouseDown, location: table.convert(NSPoint(x: 5, y: rect.midY), to: nil), modifierFlags: flags, timestamp: 0,
      windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    #expect(model.editing == nil)
    #expect(try store.item(ids[0])?.name == "直した名前")
    #expect(model.selectedIDs == [ids[2]])
    #expect(table.selectedRowIndexes == [2])
  }

  @Test func deselectingKeepsTheScrollPosition() throws {
    for i in 0..<60 { _ = try store.addItem(name: "項目\(i)", body: "\(i)", to: mail.id) }
    model.select(scope: .group(mail.id))
    controller.view.layoutSubtreeIfNeeded()
    let items = controller.items, ids = model.rows.map(\.id)
    items.table.selectRowIndexes([45], byExtendingSelection: true)
    items.table.scrollRowToVisible(0)
    let position = items.contentView.bounds.minY
    items.table.pressedRow = 0
    items.table.deselectRow(0)
    #expect(items.contentView.bounds.minY == position)
    #expect(model.selectedIDs == [ids[45]])
    #expect(model.cursorID == ids[0])
  }

  @Test func shrinkingTheRangeByAClickKeepsItsStart() throws {
    let ids = try addThree()
    let table = controller.items.table
    model.perform(.extendNext); model.perform(.extendNext)
    table.pressedRow = 1
    table.deselectRow(2)
    #expect(model.selectedIDs == Set(ids[0...1]))
    #expect(model.cursorID == ids[1])
    #expect(table.pressedRow == nil)
    model.perform(.extendNext)
    #expect(model.selectedIDs == Set(ids))
  }

  @Test func extendingAfterADistantClickStartsAtTheClickedRow() throws {
    let ids = try addThree()
    _ = try store.addItem(name: "四", body: "四", to: mail.id)
    model.reload()
    controller.items.table.selectRowIndexes([2], byExtendingSelection: true)
    #expect(model.selectedIDs == [ids[0], ids[2]])
    model.perform(.extendNext)
    #expect(model.selectedRows.map(\.name) == ["三", "四"])
  }

  @Test func theFrameIsDrawnOnTheCursorRow() throws {
    _ = try addThree()
    let table = controller.items.table
    func framed() -> [Int] {
      (0..<3).filter { (table.rowView(atRow: $0, makeIfNecessary: true) as? EmphasizedRowView)?.hasCursor == true }
    }
    #expect(framed() == [])
    model.perform(.cursorNext)
    #expect(framed() == [1])
    let shown = try #require(table.rowView(atRow: 2, makeIfNecessary: false))
    model.perform(.cursorNext)
    #expect(framed() == [2])
    #expect(table.rowView(atRow: 2, makeIfNecessary: false) === shown)
    #expect(table.selectedRowIndexes == [0])
  }

  @Test func theRowButtonCopiesOnlyThatRow() throws {
    _ = try addThree()
    model.perform(.selectAll)
    try cell().onUse()
    #expect(pasteboard.string(forType: .string) == "中身")
    #expect(model.selectedRows.count == 1)
    #expect(model.selectedID == model.rows[0].id)
  }

  @Test func everySelectedRowIsDragged() throws {
    let ids = try addThree()
    let items = controller.items
    pasteboard.clearContents()
    pasteboard.writeObjects([0, 2].compactMap { items.tableView(items.table, pasteboardWriterForRow: $0) as? NSPasteboardItem })
    #expect(ItemTableView.draggedIDs(pasteboard) == [ids[0], ids[2]])
  }

  @Test func droppingSeveralRowsOnAGroupMovesThemAll() throws {
    let ids = try addThree()
    let list = controller.groupList
    let drag = DragInfo(ids: [ids[0], ids[2]], pasteboard: pasteboard)
    #expect(list.tableView(NSTableView(), acceptDrop: drag, row: 2, dropOperation: .on))
    #expect(model.rows.map(\.id) == [ids[1]])
    #expect(try store.rows(in: .group(ItemGroup.ungroupedID), query: "").map(\.id) == [ids[0], ids[2]])
    model.perform(.undo)
    #expect(model.rows.map(\.id) == ids)
  }

  @Test func onlyASingleRowCanBeReorderedByDragging() throws {
    let ids = try addThree()
    let items = controller.items
    func operation(_ dragged: [Int64]) -> NSDragOperation {
      let drag = DragInfo(ids: dragged, pasteboard: pasteboard, source: items.table)
      return items.tableView(items.table, validateDrop: drag, proposedRow: 2, proposedDropOperation: .above)
    }
    #expect(operation([ids[0]]) == .move)
    #expect(operation([ids[0], ids[1]]) == [])
  }

  @Test func plainClickEndsTheMultipleSelectionWithoutEditing() throws {
    let ids = try addThree()
    model.perform(.selectAll)
    try click(x: cell().leading + 5)
    #expect(model.selectedIDs == [ids[0]])
    #expect(model.editing == nil)
  }

  @Test func deleteKeyWhileSearchingDeletesTheSelectedRows() throws {
    _ = try addThree()
    _ = try store.addItem(name: "三の次", body: "三の次", to: mail.id)
    model.setQuery("三")
    #expect(model.rows.count == 2)
    #expect(press("\u{F701}", 125, .shift))
    #expect(press("\u{7f}", 51, .command))
    #expect(model.rows.isEmpty)
    #expect(model.query == "三")
    #expect(try store.rows(in: .group(mail.id), query: "").map(\.name) == ["名前", "二"])
  }

  @Test func plainClickOnAnotherRowSavesTheEdit() throws {
    let ids = try addThree()
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    controller.view.layoutSubtreeIfNeeded()
    let table = controller.items.table
    controller.items.handleClick(row: 2, at: NSPoint(x: 5, y: table.rect(ofRow: 2).midY))
    #expect(try store.item(ids[0])?.name == "直した名前")
    #expect(model.selectedIDs == [ids[2]])
  }

  @Test func rightClickWhileEditingSavesTheEdit() throws {
    let ids = try addThree()
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    _ = controller.items.table.menuEntries(2)
    #expect(try store.item(ids[0])?.name == "直した名前")
    #expect(model.selectedIDs == [ids[2]])
  }

  @Test(arguments: [NSEvent.ModifierFlags.command, .shift])
  func modifiedClickSavesTheNewItemFirst(_ flags: NSEvent.ModifierFlags) throws {
    let ids = try addThree()
    let table = controller.items.table
    model.perform(.newItem)
    controller.items.editor.bodyView.string = "新しい項目"
    controller.view.layoutSubtreeIfNeeded()
    let rect = table.rect(ofRow: try #require(controller.items.tableRow(for: ids[1])))
    table.mouseDown(with: try #require(NSEvent.mouseEvent(
      with: .leftMouseDown, location: table.convert(NSPoint(x: 5, y: rect.midY), to: nil), modifierFlags: flags, timestamp: 0,
      windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    #expect(model.rows.count == 4)
    #expect(model.selectedIDs == [ids[1]])
  }

  @Test func movingAfterACopyAnnouncesOnlyTheRow() throws {
    _ = try addThree()
    var spoken: [String] = []
    controller.announce = { spoken.append($0) }
    model.perform(.copyKeepingOpen)
    #expect(spoken == [try #require(model.status).text])
    spoken = []
    model.perform(.selectNext)
    #expect(spoken == [model.spokenLabel(for: model.rows[1])])
  }

  @Test func theNumberOfSelectedRowsIsAnnounced() throws {
    _ = try addThree()
    var spoken: [String] = []
    controller.announce = { spoken.append($0) }
    model.perform(.extendNext)
    #expect(spoken == [[model.spokenLabel(for: model.rows[1]), L10n.text("item.selected"), L10n.text("item.manySelected", 2)].joined(separator: ", ")])
  }

  @Test func escapeEndsTheMultipleSelectionBeforeClosing() throws {
    _ = try addThree()
    model.perform(.extendNext)
    #expect(press("\u{1b}", 53))
    #expect(!model.hasMultipleSelection)
  }

  @Test func theNameFieldAcceptsClicksWhileEditingTheBody() throws {
    try doubleClick(x: cell().leading + ItemCell.nameWidth(in: cell().bounds.width) + 15)
    #expect(model.editing == .item(model.rows[0].id, .body))
    let event = NSEvent.mouseEvent(
      with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      eventNumber: 0, clickCount: 1, pressure: 1
    )
    #expect(controller.items.table.validateProposedFirstResponder(controller.items.editor.nameField, for: event))
  }

  @Test func doubleClickOnMarginOnlySelects() throws {
    try doubleClick(x: 3)
    #expect(model.editing == nil)
    #expect(model.status == nil)
  }

  @Test func doubleClickOnAHistoryRowTellsThatItCannotBeEdited() throws {
    model.select(scope: .history)
    try click(x: ItemCell.leading + 5)
    #expect(model.status == nil)
    controller.items.handleDoubleClick()
    #expect(model.editing == nil)
    #expect(model.status?.text == L10n.text("status.historyReadOnly"))
  }

  @Test func visibleRowsShowTheirNumber() throws {
    #expect(try cell().number == 1)
  }

  @Test func editorOpensEveryTime() {
    let table = controller.items.table
    for body in ["一", "二"] {
      let count = table.numberOfRows
      model.perform(.newItem)
      #expect(table.numberOfRows == count + 1)
      #expect(table.rect(ofRow: 0).height > 40)
      controller.items.editor.bodyView.string = body
      model.perform(.commitEdit)
    }
    for _ in 0..<2 {
      model.perform(.editName)
      #expect(table.rect(ofRow: controller.items.tableRow(for: model.selectedID)!).height > 40)
      model.perform(.commitEdit)
      #expect(table.rect(ofRow: controller.items.tableRow(for: model.selectedID)!).height < 40)
    }
  }

  @Test func editorGrowsForWrappedText() {
    let table = controller.items.table
    model.perform(.newItem)
    let short = table.rect(ofRow: 0).height
    model.perform(.cancelEdit)
    _ = try? store.updateBody(model.rows[0].id, String(repeating: "折り返す長い文。", count: 40))
    model.perform(.editName)
    #expect(table.rect(ofRow: firstRow).height > short)
  }

  @Test func savingUsesTheTextOnScreen() throws {
    let id = model.rows[0].id
    model.perform(.editBody)
    controller.items.editor.bodyView.string = "画面に見えている中身"
    model.perform(.commitEdit)
    #expect(try store.item(id)?.body == "画面に見えている中身")

    model.select(scope: .group(mail.id)); model.beginRenamingGroup()
    controller.groupList.editingField?.stringValue = "見えている名前"
    model.perform(.commitEdit)
    #expect(model.groups.first?.name == "見えている名前")
  }

  @Test func undoDoesNotReachThePreviousItem() throws {
    let body = controller.items.editor.bodyView
    _ = try store.addItem(name: "次", body: "bravo-bravo", to: mail.id)
    model.perform(.editBody)
    body.insertText("X", replacementRange: NSRange(location: 0, length: 0))
    #expect(body.undoManager?.canUndo == true)
    model.perform(.commitEdit)
    model.perform(.selectNext); model.perform(.editBody)
    #expect(body.string == "bravo-bravo")
    #expect(body.undoManager?.canUndo == false)
  }

  @Test func switchingGroupsShowsWhatHappenedToTheEdit() {
    model.perform(.newItem)
    controller.items.editor.nameField.stringValue = "名前だけ"
    model.select(scope: .group(mail.id))
    #expect(model.scope == .group(mail.id))
    #expect(controller.statusLabel.stringValue == L10n.text("status.emptyBody"))

    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    model.select(scope: .all)
    #expect(controller.statusLabel.stringValue == L10n.text("status.saved"))
    model.select(scope: .history)
    #expect(controller.statusLabel.stringValue != L10n.text("status.saved"))
  }

  @Test func leavingADuplicateGroupNameTellsThatItIsNotSaved() throws {
    _ = try store.addGroup(name: "仕事", icon: "tray")
    model.select(scope: .group(mail.id))
    model.beginRenamingGroup()
    controller.groupList.editingField?.stringValue = "仕事"
    model.select(scope: .all)
    #expect(model.scope == .all)
    #expect(model.groups.map(\.name).contains(mail.name))
    #expect(controller.statusLabel.stringValue == L10n.text("status.groupNameTaken"))
  }

  @Test func rightClickingAnotherGroupTellsThatTheEditIsNotSaved() {
    model.perform(.newItem)
    controller.items.editor.nameField.stringValue = "名前だけ"
    #expect(!controller.groupList.menuEntries(1).isEmpty)
    #expect(model.scope == .group(mail.id))
    #expect(controller.statusLabel.stringValue == L10n.text("status.emptyBody"))
  }

  @Test func quitWorksWhileTheActionsAreShown() {
    var quits = 0
    model.onQuit = { quits += 1 }
    model.perform(.showActions)
    #expect(press("q", 12, .command))
    #expect(quits == 1)
  }

  @Test func editorOpensAgainAfterReopening() {
    let table = controller.items.table
    for _ in 0..<2 {
      model.perform(.editName)
      #expect(table.rect(ofRow: firstRow).height > 40)
      model.resetForOpening()
      #expect(table.rect(ofRow: firstRow).height < 40)
    }
  }

  @Test func clickOutsideThePickerOnlyClosesIt() {
    _ = press("k", 40, .command)
    controller.view.layoutSubtreeIfNeeded()
    let middle = NSPoint(x: controller.view.bounds.midX, y: controller.view.bounds.maxY - 70)
    #expect(!controller.closePicker(forClickAt: middle))
    #expect(controller.isPickerOpen)
    #expect(controller.closePicker(forClickAt: NSPoint(x: 5, y: 5)))
    #expect(!controller.isPickerOpen)
    #expect(!controller.closePicker(forClickAt: NSPoint(x: 5, y: 5)))
  }

  @Test func rowButtonUsesTheItem() throws {
    try cell().onUse()
    #expect(pasteboard.string(forType: .string) == "中身")
  }

  @Test func clickOutsideSavesThenCloses() throws {
    let id = model.rows[0].id
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "直した名前"
    panel.focusLeftPanel()
    #expect(model.editing == nil)
    #expect(try store.item(id)?.name == "直した名前")
  }

  @Test func panelStaysOpenWhileDragging() {
    model.perform(.editName)
    controller.isDragging = true
    panel.focusLeftPanel()
    #expect(model.editing != nil)
  }

  @Test func tabMovesThroughSearchItemsAndGroups() {
    #expect(model.focus == .search)
    for expected in [Focus.items, .groups, .search] {
      #expect(press("\t", 48))
      #expect(model.focus == expected)
    }
    #expect(press("\u{19}", 48, .shift))
    #expect(model.focus == .groups)
  }

  @Test func typingOutsideTheFieldReturnsToSearch() {
    model.focus = .items
    #expect(!press("a", 0))
    #expect(model.focus == .search)
  }

  @Test func pickerTakesKeysUntilClosed() {
    #expect(press("k", 40, .command))
    #expect(controller.isPickerOpen)
    #expect(press("\u{1b}", 53))
    #expect(!controller.isPickerOpen)
  }

  @Test func leavingThePanelClosesThePicker() {
    _ = press("g", 5, .command)
    panel.focusLeftPanel()
    #expect(!controller.isPickerOpen)
  }

  @Test func groupListFollowsTheDesign() {
    let id = mail.id
    #expect(controller.groupList.entries == [.scope(.all), .scope(.group(id)), .scope(.group(ItemGroup.ungroupedID)), .add, .separator, .scope(.history)])
    model.perform(.newGroup)
    #expect(controller.groupList.entries[2] == .draft)
  }

  @Test func itemsDropOnGroupsButNotOnAll() {
    #expect(controller.groupList.dropTarget(row: 0) == nil)
    #expect(controller.groupList.dropTarget(row: 1) == mail.id)
    #expect(controller.groupList.dropTarget(row: 2) == ItemGroup.ungroupedID)
    #expect(controller.groupList.dropTarget(row: 3) == nil)
    #expect(controller.groupList.dropTarget(row: 5) == ItemGroup.unregisteredID)
  }

  @Test func emptyViewFollowsTheState() {
    #expect(controller.emptyView.isHidden)
    controller.searchField.stringValue = "無い語"
    model.setQuery("無い語")
    #expect(!controller.emptyView.isHidden)
    model.select(scope: .all)
    #expect(controller.searchField.stringValue == "無い語")
    model.perform(.newItem)
    #expect(controller.emptyView.isHidden)
    #expect(controller.searchField.stringValue == "")
  }

  @Test func historyShowsThatRecordingIsOff() {
    model.canReadClipboard = { false }
    #expect(model.recordingNotice == nil)
    model.select(scope: .history)
    #expect(model.recordingNotice == L10n.text("history.noAccess"))
    model.isRecordingPaused = { true }
    #expect(model.recordingNotice == L10n.text("history.paused"))
  }
}

/// 項目をドラッグしている間の情報の代わり
@MainActor
final class DragInfo: NSObject, NSDraggingInfo {
  let draggingPasteboard: NSPasteboard
  let draggingSource: Any?
  let draggingDestinationWindow: NSWindow? = nil
  let draggingSourceOperationMask: NSDragOperation = .move
  let draggingLocation = NSPoint.zero
  let draggedImageLocation = NSPoint.zero
  let draggedImage: NSImage? = nil
  let draggingSequenceNumber = 0
  var draggingFormation = NSDraggingFormation.default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 0
  let springLoadingHighlight = NSSpringLoadingHighlight.none

  /// nil の ids は書き込み無し
  init(ids: [Int64]?, pasteboard: NSPasteboard, source: Any? = nil) {
    draggingPasteboard = pasteboard
    draggingSource = source
    super.init()
    guard let ids else { return }
    pasteboard.clearContents()
    pasteboard.writeObjects(ids.map { id in
      let item = NSPasteboardItem()
      item.setString(String(id), forType: ItemTableView.dragType)
      return item
    })
  }

  func slideDraggedImage(to screenPoint: NSPoint) {}
  func resetSpringLoading() {}
  func enumerateDraggingItems(
    options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
    searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
  ) {}
}
