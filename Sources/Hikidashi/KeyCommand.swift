import AppKit

enum Command: Equatable {
  case selectNext, selectPrevious, extendNext, extendPrevious, selectAll, collapseSelection
  case cursorNext, cursorPrevious, toggleSelection, previousScope, nextScope
  case use(plainText: Bool), useNth(Int), copyKeepingOpen
  case editName, editBody, newItem, deleteSelection, undo, moveUp, moveDown
  case commitEdit, cancelEdit, switchEditField, insertNewline
  case newGroup, pickGroup, showActions, cycleSort, openSettings, focusNext, focusPrevious, removeLatestHistory, close, quit
}

enum Focus { case search, items, groups }

struct KeyContext {
  var isComposing: Bool
  var isEditing: Bool
  var queryIsEmpty: Bool
  var focus: Focus
  /// true なら、検索欄に文字があっても、⌘Z は項目の操作を元に戻す。
  var undoesItemsFirst = false
  var hasMultipleSelection = false
}

/// 押されたキーを操作に置き換える。nil なら入力欄に渡す。
func command(for event: NSEvent, in context: KeyContext) -> Command? {
  guard !context.isComposing else { return nil }
  let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
  return context.isEditing
    ? editingCommand(event, modifiers)
    : specialKeyCommand(event, modifiers, context) ?? letterCommand(event, modifiers, context)
}

private enum KeyCode {
  static let `return`: UInt16 = 36, enter: UInt16 = 76, tab: UInt16 = 48, escape: UInt16 = 53, delete: UInt16 = 51
  static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
}

private func editingCommand(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags) -> Command? {
  switch (event.keyCode, modifiers) {
  case (KeyCode.return, []), (KeyCode.enter, []): .commitEdit
  case (KeyCode.return, .option): .insertNewline
  case (KeyCode.escape, []): .cancelEdit
  case (KeyCode.tab, []), (KeyCode.tab, .shift): .switchEditField
  default: windowCommand(event)
  }
}

/// 常に効くキー
func windowCommand(_ event: NSEvent) -> Command? {
  guard event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command else { return nil }
  return switch event.charactersIgnoringModifiers?.lowercased() {
  case "w": .close
  case "q": .quit
  default: nil
  }
}

private func specialKeyCommand(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags, _ context: KeyContext) -> Command? {
  // 検索欄に文字があるときは、文字の編集に使うキーを検索欄に残す。
  let isEditingQuery = context.focus == .search && !context.queryIsEmpty
  let isInGroups = context.focus == .groups

  switch (event.keyCode, modifiers) {
  case (KeyCode.down, []): return isInGroups ? .nextScope : .selectNext
  case (KeyCode.up, []): return isInGroups ? .previousScope : .selectPrevious
  case (KeyCode.down, .shift): return isInGroups ? nil : .extendNext
  case (KeyCode.up, .shift): return isInGroups ? nil : .extendPrevious
  case (KeyCode.down, .option): return isInGroups ? nil : .cursorNext
  case (KeyCode.up, .option): return isInGroups ? nil : .cursorPrevious
  case (KeyCode.return, .option), (KeyCode.enter, .option): return isInGroups ? nil : .toggleSelection
  case (KeyCode.down, [.option, .command]): return .moveDown
  case (KeyCode.up, [.option, .command]): return .moveUp
  case (KeyCode.left, []): return isEditingQuery ? nil : .previousScope
  case (KeyCode.right, []): return isEditingQuery ? nil : .nextScope
  case (KeyCode.return, []), (KeyCode.enter, []): return isInGroups ? .editName : .use(plainText: false)
  case (KeyCode.return, .shift), (KeyCode.enter, .shift): return .use(plainText: true)
  case (KeyCode.delete, .command): return isEditingQuery ? nil : .deleteSelection
  case (KeyCode.delete, [.option, .command]): return .removeLatestHistory
  case (KeyCode.tab, []): return .focusNext
  case (KeyCode.tab, .shift): return .focusPrevious
  case (KeyCode.escape, []): return context.hasMultipleSelection ? .collapseSelection : .close
  default: return nil
  }
}

private func letterCommand(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags, _ context: KeyContext) -> Command? {
  let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
  switch (key, modifiers) {
  case ("z", .command): return context.focus == .search && !context.queryIsEmpty && !context.undoesItemsFirst ? nil : .undo
  case ("a", .command): return context.focus == .items || (context.focus == .search && context.queryIsEmpty) ? .selectAll : nil
  case ("c", .command): return .copyKeepingOpen
  case ("e", .command): return .editName
  case ("g", .command): return .pickGroup
  case ("k", .command): return .showActions
  case ("n", .command): return .newItem
  case ("n", [.shift, .command]): return .newGroup
  case ("s", [.shift, .command]): return .cycleSort
  case ("[", .command): return .previousScope
  case ("]", .command): return .nextScope
  case (",", .command): return .openSettings
  default:
    if let command = windowCommand(event) { return command }
    guard modifiers == .command, let number = Int(key), (1...9).contains(number) else { return nil }
    return .useNth(number)
  }
}
