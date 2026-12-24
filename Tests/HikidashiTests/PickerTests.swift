import AppKit
import HikidashiCore
import Testing
@testable import Hikidashi

@MainActor
@Suite struct PickerTests {
  let store: Store
  let model: MainModel
  let mail: ItemGroup

  init() throws {
    store = try Store.inMemory()
    mail = try store.addGroup(name: "メール", icon: "envelope")
    _ = try store.addItem(name: "登録済み", body: "a", to: mail.id)
    _ = try store.addItem(name: "", body: "履歴の文字", to: ItemGroup.unregisteredID)
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .withUniqueName())
    model.resetForOpening()
  }

  private func titles(_ entries: [PickerEntry]) -> [String] { entries.map(\.title) }

  @Test func groupPickerListsUngroupedAndUnregister() {
    #expect(titles(model.groupEntries()) == ["メール", L10n.text("scope.ungrouped"), L10n.text("picker.unregister")])
    #expect(model.groupEntries().map(\.isCurrent) == [true, false, false])
  }

  @Test func historyItemCannotBeUnregistered() {
    model.select(scope: .history)
    #expect(titles(model.groupEntries()) == ["メール", L10n.text("scope.ungrouped")])
  }

  @Test func choosingGroupRegistersHistoryItem() throws {
    model.select(scope: .history)
    model.groupEntries().first?.run()
    #expect(try store.rows(in: .group(mail.id), query: "").map(\.preview) == ["a", "履歴の文字"])
  }

  @Test func unregisteringMovesToHistory() throws {
    try #require(model.groupEntries().last).run()
    #expect(try store.rows(in: .history, query: "").count == 2)
  }

  @Test func historyItemHasNoEditAction() {
    let edit = [L10n.text("action.editName"), L10n.text("action.editBody")]
    #expect(edit.allSatisfy(titles(model.actionEntries()).contains))
    model.select(scope: .history)
    #expect(!edit.contains(where: titles(model.actionEntries()).contains))
    #expect(titles(model.actionEntries()).contains(L10n.text("action.register")))
  }

  @Test func reorderActionsAppearOnlyWhenPossible() {
    #expect(!titles(model.actionEntries()).contains(L10n.text("action.moveUp")))
    model.select(scope: .group(mail.id))
    #expect(titles(model.actionEntries()).contains(L10n.text("action.moveUp")))
  }

  @Test func reorderActionsNeedASingleItem() throws {
    try store.addItem(name: "二つ目", body: "b", to: mail.id)
    model.select(scope: .group(mail.id))
    let reorder = [L10n.text("action.moveUp"), L10n.text("action.moveDown")]
    #expect(reorder.allSatisfy(titles(model.actionEntries()).contains))
    model.perform(.selectAll)
    #expect(!reorder.contains(where: titles(model.actionEntries()).contains))
  }

  @Test func itemActionsAreOnlyForTheSelectedItem() {
    let keys = ["item.use", "action.copyKeepOpen", "action.editName", "action.editBody", "action.pickGroup", "action.delete", "menu.pause"]
    #expect(titles(model.actionEntries()) == keys.map { L10n.text($0) })
    model.canReadClipboard = { false }
    #expect(titles(model.actionEntries()).last == L10n.text("history.openSettings"))
  }

  @Test func severalItemsHaveOnlyTheActionsForAll() throws {
    try store.addItem(name: "分類なし", body: "b", to: ItemGroup.ungroupedID)
    model.reload(); model.perform(.selectAll)
    let keys = ["item.use", "action.copyKeepOpen", "action.pickGroup", "action.delete", "menu.pause"]
    #expect(titles(model.actionEntries()) == keys.map { L10n.text($0) })
    #expect(model.groupEntries().map(\.isPartlyCurrent) == [true, true, false])
    #expect(model.groupEntries().allSatisfy { !$0.isCurrent })
  }

  @Test func groupActionsIncludeIconDeleteReorder() {
    model.select(scope: .group(mail.id)); model.focus = .groups
    #expect(titles(model.actionEntries()) == ["action.groupIcon", "action.moveUp", "action.moveDown", "action.deleteGroup"].map { L10n.text($0) })
    model.select(scope: .all)
    #expect(titles(model.actionEntries()) == [L10n.text("menu.pause")])
  }

  @Test func iconEntriesChangeTheIcon() throws {
    let entry = try #require(model.iconEntries(for: mail).first { $0.icon == "terminal" })
    entry.run()
    #expect(model.groups.first?.icon == "terminal")
  }

  @Test func everyIconExists() {
    for entry in model.iconEntries(for: mail) {
      #expect(NSImage(systemSymbolName: entry.icon ?? "", accessibilityDescription: nil) != nil, "\(entry.icon ?? "")")
    }
  }

  @Test func iconsHaveReadableNames() {
    for entry in model.iconEntries(for: mail) {
      #expect(entry.title != entry.icon)
      #expect(!entry.title.hasPrefix("icon."), "\(entry.title)")
    }
  }

  @Test func recordingCanBePausedFromTheActions() {
    var toggled = 0
    model.onTogglePause = { toggled += 1 }
    model.actionEntries().first { $0.title == L10n.text("menu.pause") }?.run()
    #expect(toggled == 1)
    model.isRecordingPaused = { true }
    #expect(titles(model.actionEntries()).contains(L10n.text("action.resume")))
  }

  @Test func filterNarrowsEntries() {
    let picker = PickerState(entries: ["メール", "コマンド", "Mail"].map { PickerEntry(title: $0) {} })
    picker.filter = "ＭＡＩＬ"
    #expect(titles(picker.visible) == ["Mail"])
    picker.filter = ""
    #expect(picker.visible.count == 3)
  }

  @Test func pickerSelectionFollowsKeys() {
    var ran = ""
    let picker = PickerState(entries: ["a", "b", "ab"].map { title in PickerEntry(title: title) { ran = title } })
    picker.move(by: 1); picker.move(by: 9)
    #expect(picker.selectedIndex == 2)
    picker.filter = "b"
    #expect(picker.selectedIndex == 0)
    picker.runSelected()
    #expect(ran == "b")
    picker.filter = "無い"
    ran = ""
    picker.runSelected()
    #expect(ran == "")
  }
}
