import AppKit
@testable import CopemaneCore
import Testing
@testable import Copemane

@MainActor
@Suite struct MainModelTests {
  let pasteboard = NSPasteboard.withUniqueName()
  let store: Store
  let model: MainModel
  let mail: ItemGroup
  let events = Events()

  final class Events { var closed = 0 }

  init() throws {
    store = try Store.inMemory()
    mail = try store.addGroup(name: "メール", icon: "envelope")
    for name in ["一", "二", "三"] { _ = try store.addItem(name: name, body: "\(name)の中身", to: mail.id) }
    _ = try store.addItem(name: "分類なし", body: "分類なしの中身", to: ItemGroup.ungroupedID)
    _ = try store.addItem(name: "", body: "コピーした文字", to: ItemGroup.unregisteredID)
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: pasteboard)
    let events = events
    model.onClose = { events.closed += 1 }
    model.resetForOpening()
  }

  private var names: [String] { model.rows.map(\.name) }
  private var copied: String? { pasteboard.string(forType: .string) }

  // MARK: - 開く・選ぶ・載せる

  @Test func opensOnTheLastGroupWithFirstRowSelected() {
    model.select(scope: .group(mail.id)); model.setQuery("二"); model.focus = .items
    model.resetForOpening()
    #expect(model.scope == .group(mail.id))
    #expect(model.query == "")
    #expect(model.focus == .search)
    #expect(model.selectedRow?.name == "一")
  }

  @Test func opensOnAllWhenTheLastGroupIsGone() throws {
    model.select(scope: .group(mail.id))
    try store.deleteGroup(mail.id)
    model.resetForOpening()
    #expect(model.scope == .all)
  }

  @Test func useWritesTheFullBodyAndCloses() throws {
    let long = String(repeating: "長い", count: 1000)
    try store.updateBody(#require(model.selectedRow).id, long)
    model.reload()
    model.perform(.use)
    #expect(copied == long)
    #expect(events.closed == 1)
  }

  @Test func useCountsOnce() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.use)
    #expect(try store.item(id)?.useCount == 1)
  }

  @Test func onCopyRunsOnlyWhenACopySucceeds() {
    var copies = 0
    model.onCopy = { copies += 1 }
    for command in [Command.use, .copyKeepingOpen, .useNth(1)] { model.perform(command) }
    #expect(copies == 3)
    model.setQuery("無い語")
    for command in [Command.use, .copyKeepingOpen, .useNth(1)] { model.perform(command) }
    #expect(copies == 3)
  }

  @Test func copyKeepsTheWindowOpen() {
    model.perform(.selectNext); model.perform(.copyKeepingOpen)
    #expect(copied == "二の中身")
    #expect(events.closed == 0)
  }

  @Test func numberKeyUsesTheVisibleRow() {
    model.firstVisibleRow = { 1 }
    model.perform(.useNth(2))
    #expect(copied == "三の中身")
    model.perform(.useNth(9))
    #expect(events.closed == 1)
  }

  @Test func selectionStopsAtBothEnds() {
    model.perform(.selectPrevious)
    #expect(model.selectedRow?.name == "一")
    for _ in 0..<9 { model.perform(.selectNext) }
    #expect(model.selectedRow?.name == "分類なし")
  }

  @Test func scopesFollowTheListOrder() {
    #expect(model.scopes == [.all, .group(mail.id), .group(ItemGroup.ungroupedID), .history])
    for _ in 0..<9 { model.perform(.nextScope) }
    #expect(model.scope == .history)
    #expect(model.rows.map(\.preview) == ["コピーした文字"])
  }

  @Test func searchSelectsTheFirstMatch() {
    model.setQuery("二")
    #expect(names == ["二"])
    #expect(model.selectedRow?.name == "二")
  }

  @Test func nothingHappensWithoutSelection() {
    model.setQuery("無い語")
    for command in [Command.use, .copyKeepingOpen, .editName, .deleteSelection, .moveUp] { model.perform(command) }
    #expect(copied == nil)
    #expect(events.closed == 0)
    #expect(model.emptyState == .noResults("無い語"))
  }

  @Test func returnSearchesEverywhereWhenNothingIsFound() {
    model.select(scope: .history)
    model.setQuery("二")
    #expect(model.rows.isEmpty)
    model.perform(.use)
    #expect(model.scope == .all)
    #expect(names == ["二"])
    #expect(events.closed == 0)
  }

  // MARK: - 編集

  @Test func editingSavesBothFields() throws {
    model.perform(.editName)
    #expect(model.editing == .item(model.selectedRow?.id, .name))
    #expect(model.draftBody == "一の中身")
    model.draftName = "新しい名前"
    model.perform(.switchEditField)
    #expect(model.editing == .item(model.selectedRow?.id, .body))
    model.draftBody = "新しい中身"
    model.perform(.commitEdit)
    #expect(model.editing == nil)
    #expect(model.selectedRow?.name == "新しい名前")
    #expect(model.selectedRow?.preview == "新しい中身")
  }

  @Test func clearingBodyKeepsTheOldText() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.editName)
    model.draftBody = " \n"
    model.perform(.commitEdit)
    #expect(model.editing != nil)
    #expect(model.status?.isError == true)
    model.finishEditing()
    #expect(model.editing == nil)
    #expect(try store.item(id)?.body == "一の中身")
  }

  @Test func escapeRestoresBothFields() throws {
    let before = try store.item(#require(model.selectedRow).id)
    model.perform(.editName)
    model.draftName = "x"; model.draftBody = "y"
    model.perform(.cancelEdit)
    #expect(model.editing == nil)
    #expect(try store.item(before!.id) == before)
  }

  @Test func closingSavesTheEdit() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.editName)
    model.draftName = "閉じる前に直した"
    model.finishEditing()
    #expect(try store.item(id)?.name == "閉じる前に直した")
  }

  @Test func historyItemCannotBeEdited() {
    model.select(scope: .history)
    model.perform(.editName)
    #expect(model.editing == nil)
    #expect(model.status?.isError == true)
  }

  @Test func newItemInAllGoesToUngrouped() throws {
    model.perform(.newItem)
    #expect(model.editing == .item(nil, .name))
    model.draftName = "追加"; model.draftBody = "追加の中身"
    model.perform(.commitEdit)
    #expect(model.selectedRow?.name == "追加")
    #expect(model.selectedRow?.groupID == ItemGroup.ungroupedID)
  }

  @Test func newItemGoesToTheOpenGroup() {
    model.select(scope: .group(mail.id))
    model.perform(.newItem)
    model.draftBody = "追加の中身"
    model.perform(.commitEdit)
    #expect(model.selectedRow?.groupID == mail.id)
  }

  @Test func newItemFromHistoryMovesToAll() {
    model.select(scope: .history)
    model.perform(.newItem)
    #expect(model.scope == .all)
  }

  @Test func cancelledNewItemIsNotStored() throws {
    let count = try store.rows(in: .all, query: "").count
    model.perform(.newItem); model.draftName = "途中"
    model.perform(.cancelEdit)
    model.perform(.newItem)
    model.perform(.commitEdit)
    #expect(model.editing == nil)
    #expect(try store.rows(in: .all, query: "").count == count)
  }

  /// 編集中に別の編集を始めても、書きかけを失わない。
  @Test func startingAnotherEditSavesTheCurrentOne() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.editName)
    model.draftName = "追加の前に直した"
    model.perform(.newItem)
    #expect(try store.item(id)?.name == "追加の前に直した")
    #expect(model.editing == .item(nil, .name))

    model.draftBody = "続けて追加した中身"
    model.perform(.newItem)
    #expect(model.rows.last?.preview == "続けて追加した中身")
    model.perform(.cancelEdit)

    model.select(scope: .group(mail.id))
    model.perform(.editName)
    model.draftName = "改名の前に直した"
    model.beginRenamingGroup()
    #expect(try store.item(id)?.name == "改名の前に直した")
    #expect(model.editing == .group(mail.id))
  }

  @Test func reopeningSavesTheEdit() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.editName)
    model.draftName = "開き直す前に直した"
    model.resetForOpening()
    #expect(try store.item(id)?.name == "開き直す前に直した")
  }

  @Test func failedSaveKeepsTheEdit() throws {
    model.perform(.editName)
    model.draftName = "保存できない"
    try store.close()
    #expect(!model.finishEditing())
    model.select(scope: .history)
    model.resetForOpening()
    #expect(model.scope == .all)
    #expect(model.editing != nil)
    #expect(model.draftName == "保存できない")
    #expect(model.status?.isError == true)
  }

  @Test func leavingWithAnEmptyBodyKeepsTheNewName() throws {
    let id = try #require(model.selectedRow).id
    model.perform(.editName)
    model.draftName = "名前だけ直した"; model.draftBody = ""
    #expect(model.finishEditing())
    #expect(try store.item(id)?.name == "名前だけ直した")
    #expect(try store.item(id)?.body == "一の中身")
  }

  @Test func veryLongBodyIsNotEditedInTheList() throws {
    try store.updateBody(#require(model.selectedRow).id, String(repeating: "a", count: MainModel.longestEditableBody + 1))
    model.perform(.editName)
    #expect(model.editing == nil)
    #expect(model.status?.isError == true)
  }

  // MARK: - 削除・移動・元に戻す

  @Test func undoBringsBackADeletedGroup() throws {
    model.perform(.deleteSelection)
    model.select(scope: .group(mail.id)); model.setSortMode(.name)
    model.focus = .groups
    model.perform(.deleteSelection)
    #expect(model.groups.isEmpty)
    model.perform(.undo)
    #expect(model.groups == [mail])
    #expect(model.scope == .group(mail.id))
    #expect(model.sortMode == .name)
    #expect(try store.rows(in: .group(mail.id), query: "").count == 2)
    #expect(try store.rows(in: .group(ItemGroup.ungroupedID), query: "").count == 1)
    model.perform(.undo)
    #expect(try store.rows(in: .group(mail.id), query: "").count == 3)
  }

  @Test func failedUndoCanBeTriedAgain() throws {
    model.select(scope: .group(mail.id)); model.focus = .groups
    model.perform(.deleteSelection)
    try store.queue.write { try $0.execute(sql: "CREATE TRIGGER fail BEFORE INSERT ON itemGroup BEGIN SELECT RAISE(ABORT, ''); END") }
    model.perform(.undo)
    #expect(model.status?.isError == true)
    try store.queue.write { try $0.execute(sql: "DROP TRIGGER fail") }
    model.perform(.undo)
    #expect(model.groups == [mail])
  }

  @Test func deletedGroupComesBackEvenIfItsNameIsTaken() {
    model.select(scope: .group(mail.id)); model.focus = .groups
    model.perform(.deleteSelection)
    for name in ["メール", "メール 2"] {
      model.perform(.newGroup)
      model.draftName = name
      model.perform(.commitEdit)
    }
    model.perform(.undo)
    #expect(model.groups.map(\.name).sorted() == ["メール", "メール 2", "メール 3"])
    let restored = "メール 3"
    #expect(model.selectedGroup?.name == restored)
    let items = ["一", "二", "三"]
    #expect(names == items)
  }

  @Test func startingAnotherEditTellsThatTheFirstIsNotSaved() {
    for next in [Command.newItem, .newGroup] {
      model.perform(.newItem)
      model.draftName = "名前だけ"
      model.perform(next)
      #expect(model.editing != nil)
      #expect(model.status?.text == L10n.text("status.emptyBody"))
      model.perform(.cancelEdit)
    }
  }

  @Test func doubleClickingAnotherGroupTellsThatTheEditIsNotSaved() {
    model.perform(.newItem)
    model.draftName = "名前だけ"
    model.select(scope: .group(mail.id))
    model.beginRenamingGroup()
    #expect(model.editing == .group(mail.id))
    #expect(model.status?.text == L10n.text("status.emptyBody"))
    model.perform(.cancelEdit)
    #expect(model.status == nil)
  }

  @Test func leavingAnEmptiedGroupNameKeepsTheOldNameSilently() {
    model.select(scope: .group(mail.id))
    model.beginRenamingGroup()
    model.draftName = " "
    #expect(model.finishEditing())
    #expect(model.status == nil)
    #expect(model.groups == [mail])
  }

  @Test func leavingWithOnlyANameTellsThatItIsNotSaved() {
    model.perform(.newItem)
    model.draftName = "名前だけ"
    #expect(model.finishEditing())
    #expect(model.status?.text == L10n.text("status.emptyBody"))
    model.perform(.newItem)
    model.select(scope: .history)
    #expect(model.status == nil)
  }

  @Test func undoAfterMovingWhileSearching() {
    model.setQuery("一")
    #expect(!model.undoesItemsFirst)
    model.moveSelection(to: ItemGroup.ungroupedID)
    #expect(model.undoesItemsFirst)
    model.setQuery("一の")
    #expect(!model.undoesItemsFirst)
  }

  @Test func undoIsForgottenAfterRestoringABackup() {
    model.perform(.deleteSelection)
    model.forgetUndo()
    model.perform(.undo)
    #expect(names.count == 3)
  }

  @Test func undoRestoresDeletionAndMove() {
    let before = names
    model.perform(.deleteSelection)
    #expect(names == ["二", "三", "分類なし"])
    #expect(model.selectedRow?.name == "二")
    model.moveSelection(to: ItemGroup.ungroupedID)
    #expect(names == ["三", "分類なし", "二"])
    model.perform(.undo); model.perform(.undo)
    #expect(names == before)
    model.perform(.undo)
    #expect(names == before)
  }

  // MARK: - 複数の選択

  private var selected: [String] { model.selectedRows.map(\.name) }

  @Test func shiftArrowsExtendAndShrinkTheRange() {
    model.perform(.selectNext)
    model.perform(.extendNext); model.perform(.extendNext)
    #expect(selected == ["二", "三", "分類なし"])
    model.perform(.extendPrevious)
    #expect(selected == ["二", "三"])
    model.perform(.extendPrevious); model.perform(.extendPrevious)
    #expect(selected == ["一", "二"])
    model.perform(.selectNext)
    #expect(selected == ["二"])
  }

  @Test func distantRowsCanBeToggledByKeyboard() {
    model.perform(.cursorNext); model.perform(.cursorNext)
    #expect(selected == ["一"])
    model.perform(.toggleSelection)
    #expect(selected == ["一", "三"])
    model.perform(.toggleSelection); model.perform(.toggleSelection)
    #expect(selected == ["一", "三"])
    model.perform(.collapseSelection)
    #expect(selected == ["三"])
    model.perform(.toggleSelection)
    #expect(selected == ["三"])
  }

  @Test func extendingStartsAtTheCursor() {
    model.perform(.cursorNext); model.perform(.cursorNext)
    model.perform(.extendNext)
    #expect(selected == ["三", "分類なし"])
  }

  @Test func extendingAfterDeselectingStartsAtTheCursor() {
    model.perform(.cursorNext); model.perform(.cursorNext); model.perform(.cursorNext)
    model.perform(.toggleSelection)
    #expect(selected == ["一", "分類なし"])
    model.perform(.cursorPrevious); model.perform(.cursorPrevious); model.perform(.cursorPrevious)
    model.perform(.toggleSelection)
    #expect(selected == ["分類なし"])
    model.perform(.extendNext)
    #expect(selected == ["一", "二"])
  }

  @Test func operationsUseTheSelectionInsteadOfTheCursor() throws {
    model.perform(.cursorNext)
    model.perform(.copyKeepingOpen)
    #expect(copied == "一の中身")
    model.moveSelection(to: ItemGroup.ungroupedID)
    #expect(names == ["二", "三", "分類なし", "一"])
    model.perform(.cursorPrevious)
    model.perform(.deleteSelection)
    #expect(names == ["二", "三", "分類なし"])
  }

  @Test func aNumberCopiesOnlyThatRow() {
    model.perform(.selectAll)
    model.perform(.useNth(2))
    #expect(copied == "二の中身")
    #expect(selected == ["二"])
  }

  @Test func searchAfterReopeningStaysInTheLastGroup() {
    model.select(scope: .group(mail.id))
    model.resetForOpening()
    model.setQuery("中身")
    #expect(names == ["一", "二", "三"])
  }

  @Test func severalItemsMoveAndComeBackWithOneUndo() {
    let before = names
    model.perform(.extendNext)
    model.moveSelection(to: ItemGroup.ungroupedID)
    #expect(names == ["三", "分類なし", "一", "二"])
    #expect(selected == ["一", "二"])
    #expect(model.status?.text == L10n.text("status.movedMany", 2, L10n.text("scope.ungrouped")))
    model.perform(.undo)
    #expect(names == before)
    #expect(selected == ["一", "二"])
  }

  @Test func onlyItemsOutsideTheTargetAreMovedAndCounted() {
    model.perform(.selectAll)
    model.moveSelection(to: mail.id)
    #expect(names == ["一", "二", "三", "分類なし"])
    #expect(model.status?.text == L10n.text("status.moved", "メール"))
  }

  @Test func severalItemsAreDeletedAndComeBackWithOneUndo() {
    let before = names
    model.perform(.selectNext); model.perform(.extendNext)
    model.perform(.deleteSelection)
    #expect(names == ["一", "分類なし"])
    #expect(selected == ["分類なし"])
    model.perform(.undo)
    #expect(names == before)
  }

  @Test func severalHistoryItemsAreRegisteredTogether() throws {
    _ = try store.addItem(name: "", body: "もう 1 つ", to: ItemGroup.unregisteredID)
    model.select(scope: .history)
    model.perform(.selectAll)
    model.moveSelection(to: mail.id)
    #expect(model.rows.isEmpty)
    #expect(try store.rows(in: .group(mail.id), query: "").count == 5)
  }

  @Test func severalBodiesAreJoinedInListOrder() throws {
    try store.updateBody(model.rows[0].id, "改行つき\n")
    model.perform(.extendNext); model.perform(.extendNext)
    model.perform(.use)
    #expect(copied == "改行つき\n二の中身\n三の中身")
    #expect(events.closed == 1)
  }

  @Test func editingAndReorderingNeedASingleItem() {
    model.select(scope: .group(mail.id))
    model.perform(.extendNext)
    for command in [Command.editName, .moveDown] {
      model.perform(command)
      #expect(model.editing == nil)
      #expect(model.status?.text == L10n.text("status.oneOnly"))
    }
    #expect(names == ["一", "二", "三"])
  }

  @Test func selectionSurvivesReloadAndEndsWithTheScopeOrTheQuery() throws {
    model.perform(.extendNext)
    try store.delete([model.rows[1].id])
    model.reload()
    #expect(selected == ["一"])
    model.perform(.extendNext)
    model.setQuery("三")
    #expect(selected == ["三"])
    model.setQuery(""); model.perform(.selectAll); model.select(scope: .group(mail.id))
    #expect(selected == ["一"])
  }

  @Test func everySelectedRowSurvivesReload() throws {
    model.perform(.extendNext); model.perform(.extendNext)
    model.reload()
    #expect(selected == ["一", "二", "三"])
    try store.delete([model.rows[1].id])
    model.reload()
    #expect(selected == ["一", "三"])
  }

  @Test func copyingAMissingItemKeepsTheClipboard() throws {
    model.perform(.extendNext)
    pasteboard.clearContents()
    pasteboard.setString("前の文字", forType: .string)
    try store.delete([model.rows[1].id])
    model.perform(.use)
    #expect(copied == "前の文字")
    #expect(events.closed == 0)
    #expect(model.status?.text == L10n.text("status.failed"))
  }

  @Test(arguments: [ListScope.history, .group(ItemGroup.ungroupedID)])
  func opensOnTheLastBuiltInList(_ scope: ListScope) {
    model.select(scope: scope)
    model.resetForOpening()
    #expect(model.scope == scope)
  }

  @Test func selectingSeveralWhileSearchingMovesTheFocusToTheList() {
    model.setQuery("の中身")
    model.perform(.extendNext)
    #expect(model.focus == .items)
  }

  @Test func moreItemsThanTheHistoryLimitStayRegistered() throws {
    model.historyLimit = { 3 }
    model.perform(.selectAll)
    model.moveSelection(to: ItemGroup.unregisteredID)
    #expect(names.count == 4)
    #expect(model.status?.text == L10n.text("status.historyLimit", 3))
    #expect(model.status?.isError == true)
    model.perform(.collapseSelection); model.perform(.extendNext); model.perform(.extendNext)
    model.moveSelection(to: ItemGroup.unregisteredID)
    #expect(names == ["分類なし"])
    #expect(try store.rows(in: .history, query: "").count == 4)
  }

  @Test func windowsLineEndingsAreNotDoubled() throws {
    try store.updateBody(model.rows[0].id, "改行つき\r\n")
    model.perform(.extendNext)
    model.perform(.use)
    #expect(copied == "改行つき\r\n二の中身")
  }

  @Test func everyCopiedItemIsCounted() throws {
    model.perform(.extendNext)
    let ids = model.selectedRows.map(\.id)
    model.perform(.use)
    #expect(try ids.map { try store.item($0)?.useCount } == [1, 1])
  }

  @Test func deletingDistantOrLastItemsSelectsTheNearest() {
    model.perform(.cursorNext); model.perform(.cursorNext); model.perform(.toggleSelection)
    model.perform(.deleteSelection)
    #expect(selected == ["分類なし"])
    model.perform(.undo)
    model.select(rowID: model.rows.last?.id)
    model.perform(.deleteSelection)
    #expect(selected == ["三"])
  }

  @Test func movingTheCursorAloneMovesTheFocusToTheList() {
    model.perform(.cursorNext)
    #expect(model.focus == .items)
  }

  @Test func headingsAreHiddenWithoutGroups() throws {
    try store.deleteGroup(mail.id)
    model.reload()
    #expect(!model.startsSection(at: 0))
  }

  @Test func headingsAppearOnlyInAll() {
    #expect(model.rows.indices.filter(model.startsSection) == [0, 3])
    model.select(scope: .group(mail.id))
    #expect(!model.startsSection(at: 0))
  }

  @Test func choosingAGroupRegistersHistoryItem() throws {
    model.select(scope: .history)
    model.moveSelection(to: mail.id)
    #expect(model.rows.isEmpty)
    #expect(try store.rows(in: .group(mail.id), query: "").last?.preview == "コピーした文字")
  }

  @Test func removeLatestHistoryKeepsSavedItems() throws {
    model.perform(.removeLatestHistory)
    #expect(try store.rows(in: .history, query: "").isEmpty)
    #expect(names.count == 4)
  }

  @Test func removeLatestHistoryTellsWhatHappened() {
    model.perform(.removeLatestHistory)
    #expect(model.status?.text == L10n.text("status.latestRemoved"))
    model.perform(.removeLatestHistory)
    #expect(model.status?.text == L10n.text("status.noHistory"))
  }

  @Test func removeLatestHistoryIncludesACopyNotYetDetected() throws {
    let store = store
    model.checkClipboard = { _ = try? store.addItem(name: "", body: "今コピーした", to: ItemGroup.unregisteredID) }
    model.perform(.removeLatestHistory)
    #expect(try store.rows(in: .history, query: "").map(\.preview) == ["コピーした文字"])
  }

  // MARK: - 操作の失敗

  @Test(arguments: [false, true])
  func deletingOrMovingAnItemRemovedElsewhereRefreshesTheList(moves: Bool) throws {
    model.perform(.selectNext)
    let gone = try #require(model.selectedRow).id
    try store.delete([gone])
    if moves { model.move(rowIDs: [gone], to: ItemGroup.ungroupedID) } else { model.perform(.deleteSelection) }
    #expect(model.status == MainModel.Status(text: L10n.text("status.failed"), isError: true))
    #expect(names == ["一", "三", "分類なし"])
    #expect(model.selectedRow?.name == "一")
  }

  @Test func deletingASelectionPartlyRemovedElsewhereKeepsTheRestSelected() throws {
    model.perform(.extendNext)
    let kept = model.rows[0].id, gone = model.rows[1].id
    try store.delete([gone])
    model.perform(.deleteSelection)
    #expect(model.status == MainModel.Status(text: L10n.text("status.failed"), isError: true))
    #expect(try store.item(kept) != nil)
    #expect(names == ["一", "三", "分類なし"])
    #expect(model.selectedIDs == [kept])
  }

  @Test func aFailedSaveKeepsTheListUntilTheEditIsCancelled() throws {
    let edited = try #require(model.selectedRow).id
    let other = model.rows[2].id
    model.perform(.editName)
    model.draftName = "保存できない名前"
    try store.delete([edited, other])
    model.perform(.commitEdit)
    #expect(model.status == MainModel.Status(text: L10n.text("status.saveFailed"), isError: true))
    #expect(model.editing == .item(edited, .name))
    #expect(model.draftName == "保存できない名前")
    #expect(names == ["一", "二", "三", "分類なし"])
    model.perform(.cancelEdit)
    #expect(names == ["二", "分類なし"])
  }

  @Test func aFailureWithUnreadableDataIsReportedWithoutRepeating() throws {
    var reports = 0
    model.onStatusChange = { reports += 1 }
    try store.close()
    model.perform(.deleteSelection)
    #expect(model.status == MainModel.Status(text: L10n.text("status.failed"), isError: true))
    #expect((1...2).contains(reports))
  }

  // MARK: - 並べ替え

  @Test func itemsMoveInsideAManualGroup() {
    model.select(scope: .group(mail.id))
    model.perform(.moveDown)
    #expect(names == ["二", "一", "三"])
    model.perform(.moveDown); model.perform(.moveDown)
    #expect(names == ["二", "三", "一"])
    model.perform(.moveUp)
    #expect(names == ["二", "一", "三"])
  }

  @Test func reorderIsRefusedOutsideManualSort() throws {
    model.perform(.moveDown)
    #expect(names == ["一", "二", "三", "分類なし"])
    #expect(model.status?.isError == true)
    model.select(scope: .group(mail.id))
    #expect(model.canReorder)
    model.setQuery("中身")
    #expect(!model.canReorder)
    model.setQuery("")
    model.perform(.cycleSort)
    #expect(!model.canReorder)
  }

  @Test func sortCyclesAndIsRemembered() {
    model.select(scope: .group(mail.id))
    model.perform(.cycleSort)
    #expect(model.sortMode == .name)
    model.select(scope: .all)
    #expect(model.sortMode == .manual)
    model.select(scope: .group(mail.id))
    #expect(model.sortMode == .name)
    model.perform(.cycleSort); model.perform(.cycleSort)
    #expect(model.sortMode == .manual)
  }

  @Test func historyIgnoresSortKey() throws {
    model.select(scope: .history)
    model.perform(.cycleSort)
    #expect(try store.sortMode(.history) == .manual)
  }

  // MARK: - グループ

  @Test func newGroupIsNamedThenOpened() throws {
    model.perform(.newGroup)
    #expect(model.editing == .group(nil))
    model.draftName = "コマンド"
    model.perform(.commitEdit)
    let added = try #require(try store.groups().last)
    #expect(added.name == "コマンド")
    #expect(model.scope == .group(added.id))
    #expect(model.emptyState == .emptyGroup)
  }

  @Test func takenGroupNameStaysInTheField() {
    model.perform(.newGroup)
    model.draftName = "メール"
    model.perform(.commitEdit)
    #expect(model.editing == .group(nil))
    #expect(model.status?.isError == true)
    model.finishEditing()
    #expect(model.editing == nil)
    #expect(model.groups.count == 1)
  }

  @Test func returnInGroupListRenames() {
    model.select(scope: .group(mail.id)); model.focus = .groups
    model.perform(.editName)
    #expect(model.editing == .group(mail.id))
    model.draftName = "手紙"
    model.perform(.commitEdit)
    #expect(model.groups.map(\.name) == ["手紙"])
  }

  @Test func deleteInGroupListDeletesTheGroup() throws {
    model.select(scope: .group(mail.id)); model.focus = .groups
    model.perform(.deleteSelection)
    #expect(model.groups.isEmpty)
    #expect(model.scope == .group(ItemGroup.ungroupedID))
    #expect(names == ["分類なし", "一", "二", "三"])
  }

  @Test func fixedScopesCannotBeRenamedOrDeleted() {
    model.focus = .groups
    for scope in [ListScope.all, .group(ItemGroup.ungroupedID), .history] {
      model.select(scope: scope)
      model.perform(.editName); model.perform(.deleteSelection)
      #expect(model.editing == nil)
    }
    #expect(names.count == 1)
    #expect(model.groups.count == 1)
  }

  @Test func groupsMoveFromTheGroupList() throws {
    let command = try store.addGroup(name: "コマンド", icon: "terminal")
    model.reload()
    model.select(scope: .group(command.id)); model.focus = .groups
    model.perform(.moveUp)
    #expect(model.groups.map(\.name) == ["コマンド", "メール"])
    model.perform(.moveDown)
    #expect(model.groups.map(\.name) == ["メール", "コマンド"])
  }

  // MARK: - 状態の表示

  @Test func emptyStates() throws {
    #expect(model.emptyState == nil)
    let empty = MainModel(store: try Store.inMemory(), writer: ClipboardWriter(), pasteboard: pasteboard)
    empty.resetForOpening()
    #expect(empty.emptyState == .nothingSaved)
    empty.select(scope: .history)
    #expect(empty.emptyState == .emptyHistory)
    empty.canReadClipboard = { false }
    #expect(empty.emptyState == .noClipboardAccess)
    empty.isRecordingPaused = { true }
    #expect(empty.emptyState == .paused)
    empty.setQuery("無い語")
    #expect(empty.emptyState == .noResults("無い語"))
    empty.perform(.newItem)
    #expect(empty.emptyState == nil)
  }

  @Test func historyRowIsReadAsUnregistered() {
    #expect(model.spokenLabel(for: model.rows[0]) == "一, 一の中身")
    model.select(scope: .history)
    let label = model.spokenLabel(for: model.rows[0])
    #expect(label.contains(L10n.text("scope.unregistered")))
    #expect(label.contains("コピーした文字"))
  }

  @Test func newCopyKeepsTheSelection() throws {
    model.select(scope: .history)
    let id = model.selectedRow?.id
    _ = try store.addItem(name: "", body: "後からコピー", to: ItemGroup.unregisteredID, now: .now + 10)
    model.reload()
    #expect(model.rows.count == 2)
    #expect(model.selectedRow?.id == id)
  }
}
