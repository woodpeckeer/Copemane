import AppKit
import Testing
@testable import Hikidashi

private enum Key {
  static let `return`: UInt16 = 36, enter: UInt16 = 76, escape: UInt16 = 53, tab: UInt16 = 48, delete: UInt16 = 51
  static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
}

private func press(_ characters: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
  NSEvent.keyEvent(
    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}

@MainActor
@Suite struct KeyCommandTests {
  private let idle = KeyContext(isComposing: false, isEditing: false, queryIsEmpty: true, focus: .search)

  @Test func everyKeyInTheDesignIsAssigned() {
    let table: [(NSEvent, Command)] = [
      (press("", Key.down), .selectNext), (press("", Key.up), .selectPrevious),
      (press("", Key.left), .previousScope), (press("", Key.right), .nextScope),
      (press("\r", Key.return), .use), (press("\u{3}", Key.enter), .use),
      (press("\r", Key.return, .shift), .use),
      (press("c", 8, .command), .copyKeepingOpen), (press("e", 14, .command), .editName),
      (press("g", 5, .command), .pickGroup), (press("n", 45, .command), .newItem),
      (press("\u{7f}", Key.delete, .command), .deleteSelection), (press("z", 6, .command), .undo),
      (press("", Key.up, [.option, .command]), .moveUp), (press("", Key.down, [.option, .command]), .moveDown),
      (press("N", 45, [.shift, .command]), .newGroup), (press("\t", Key.tab), .focusNext),
      (press("\u{19}", Key.tab, .shift), .focusPrevious),
      (press("[", 33, .command), .previousScope), (press("]", 30, .command), .nextScope),
      (press("k", 40, .command), .showActions), (press("S", 1, [.shift, .command]), .cycleSort),
      (press(",", 43, .command), .openSettings), (press("\u{7f}", Key.delete, [.option, .command]), .removeLatestHistory),
      (press("\u{1b}", Key.escape), .close), (press("w", 13, .command), .close),
      (press("q", 12, .command), .quit),
    ]
    for (event, expected) in table {
      #expect(command(for: event, in: idle) == expected, "\(event.keyCode) \(event.modifierFlags.rawValue)")
    }
    for n in 1...9 { #expect(command(for: press("\(n)", 0, .command), in: idle) == .useNth(n)) }
  }

  @Test func arrowsCarryFunctionFlagsFromTheKeyboard() {
    #expect(command(for: press("", Key.down, [.function, .numericPad]), in: idle) == .selectNext)
    #expect(command(for: press("e", 14, [.command, .capsLock]), in: idle) == .editName)
  }

  @Test func undoFollowsTheLastOperation() {
    var searching = idle
    searching.queryIsEmpty = false
    #expect(command(for: press("z", 6, .command), in: searching) == nil)
    searching.undoesItemsFirst = true
    #expect(command(for: press("z", 6, .command), in: searching) == .undo)
  }

  @Test func closingAndQuittingWorkWhileEditing() {
    var editing = idle
    editing.isEditing = true
    #expect(command(for: press("w", 13, .command), in: editing) == .close)
    #expect(command(for: press("q", 12, .command), in: editing) == .quit)
  }

  @Test func selectionKeys() {
    let table: [(NSEvent, Command)] = [
      (press("", Key.down, .shift), .extendNext), (press("", Key.up, .shift), .extendPrevious),
      (press("", Key.down, .option), .cursorNext), (press("", Key.up, .option), .cursorPrevious),
      (press("\r", Key.return, .option), .toggleSelection), (press("a", 0, .command), .selectAll),
    ]
    for (event, expected) in table { #expect(command(for: event, in: idle) == expected) }
    var searching = idle
    searching.queryIsEmpty = false
    #expect(command(for: press("a", 0, .command), in: searching) == nil)
    searching.focus = .items
    #expect(command(for: press("a", 0, .command), in: searching) == .selectAll)
    var several = idle
    several.hasMultipleSelection = true
    #expect(command(for: press("\u{1b}", Key.escape), in: several) == .collapseSelection)
    #expect(command(for: press("w", 13, .command), in: several) == .close)
    var groups = idle
    groups.focus = .groups
    #expect(command(for: press("", Key.down, .shift), in: groups) == nil)
    #expect(command(for: press("\r", Key.return, .option), in: groups) == nil)
  }

  @Test func typingGoesToTheField() {
    #expect(command(for: press("a", 0), in: idle) == nil)
    #expect(command(for: press("1", 18), in: idle) == nil)
    #expect(command(for: press("v", 9, .command), in: idle) == nil)
  }

  @Test(arguments: [Key.return, Key.escape, Key.up, Key.down, Key.tab, Key.left])
  func composingKeysBelongToTheInputMethod(code: UInt16) {
    for isEditing in [true, false] {
      let context = KeyContext(isComposing: true, isEditing: isEditing, queryIsEmpty: false, focus: .search)
      #expect(command(for: press("", code), in: context) == nil)
    }
  }

  @Test func keysThatEditTheQueryAreLeftToTheField() {
    let searching = KeyContext(isComposing: false, isEditing: false, queryIsEmpty: false, focus: .search)
    #expect(command(for: press("", Key.left), in: searching) == nil)
    #expect(command(for: press("", Key.right), in: searching) == nil)
    #expect(command(for: press("\u{7f}", Key.delete, .command), in: searching) == nil)
    #expect(command(for: press("z", 6, .command), in: searching) == nil)
    #expect(command(for: press("[", 33, .command), in: searching) == .previousScope)
    #expect(command(for: press("", Key.down), in: searching) == .selectNext)
  }

  @Test func queryDoesNotBlockKeysOutsideTheField() {
    let table = KeyContext(isComposing: false, isEditing: false, queryIsEmpty: false, focus: .items)
    #expect(command(for: press("\u{7f}", Key.delete, .command), in: table) == .deleteSelection)
    #expect(command(for: press("", Key.left), in: table) == .previousScope)
  }

  @Test func groupListUsesArrowsForScopesAndReturnForRenaming() {
    let groups = KeyContext(isComposing: false, isEditing: false, queryIsEmpty: true, focus: .groups)
    #expect(command(for: press("", Key.down), in: groups) == .nextScope)
    #expect(command(for: press("", Key.up), in: groups) == .previousScope)
    #expect(command(for: press("\r", Key.return), in: groups) == .editName)
  }

  @Test func editingKeepsTextKeys() {
    let editing = KeyContext(isComposing: false, isEditing: true, queryIsEmpty: true, focus: .items)
    #expect(command(for: press("\r", Key.return), in: editing) == .commitEdit)
    #expect(command(for: press("\u{1b}", Key.escape), in: editing) == .cancelEdit)
    #expect(command(for: press("\t", Key.tab), in: editing) == .switchEditField)
    #expect(command(for: press("\u{19}", Key.tab, .shift), in: editing) == .switchEditField)
    #expect(command(for: press("\r", Key.return, .option), in: editing) == .insertNewline)
    for event in [press("1", 18, .command), press("c", 8, .command), press("z", 6, .command), press("\u{7f}", Key.delete, .command), press("", Key.up)] {
      #expect(command(for: event, in: editing) == nil)
    }
  }
}
