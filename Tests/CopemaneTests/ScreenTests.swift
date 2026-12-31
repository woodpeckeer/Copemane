import AppKit
import CopemaneCore
import Testing
@testable import Copemane

extension AppEventTests {
  /// ウインドウを操作し、操作のたびに、実際に表示されている画像を調べる。
  @MainActor
  @Suite(.serialized) struct ScreenTests {
    nonisolated static let styles = [Copemane.WindowStyle(theme: .simple, brightness: .light), Copemane.WindowStyle(theme: .drawer, brightness: .dark)]

    let store: Store
    let mail: ItemGroup

    init() throws {
      store = try Store.inMemory()
      mail = try store.addGroup(name: "メール", icon: "envelope")
      let work = try store.addGroup(name: "仕事", icon: "folder")
      for name in ["一", "二", "三", "四", "五"] { _ = try store.addItem(name: name, body: name + "の値", to: mail.id) }
      for name in ["六", "七"] { _ = try store.addItem(name: name, body: name + "の値", to: work.id) }
      _ = try store.addItem(name: "", body: "履歴の文字", to: ItemGroup.unregisteredID)
    }

    /// メールのグループを開いたウインドウ
    private func openMailGroup(_ style: Copemane.WindowStyle) throws -> OffscreenAppWindow {
      let app = try OffscreenAppWindow(style, store: store)
      app.model.select(scope: .group(mail.id))
      return app
    }

    /// 並び順のメニューを開いて選んだのと同じ操作
    private func chooseSort(_ title: String, in app: OffscreenAppWindow) throws {
      func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
      let button = try #require(descendants(app.controller.view).lazy.compactMap { $0 as? NSPopUpButton }.first { $0.itemTitles.contains(title) })
      button.selectItem(withTitle: title)
      button.sendAction(button.action, to: button.target)
      #expect(button.titleOfSelectedItem == title)
    }

    @Test(arguments: [nil, Command.editName, .newItem, .newGroup])
    func theSortOrderCanBeChosenWhileEditing(command: Command?) throws {
      let app = try openMailGroup(Self.styles[0])
      defer { app.close() }
      if let command {
        app.model.perform(command)
        try app.type("編集した名前")
      }
      try chooseSort(L10n.text("sort.name"), in: app)
      #expect(app.model.editing == nil)
      #expect(app.model.sortMode == .name)
      #expect(try store.sortMode(app.model.scope) == .name)
    }

    @Test func theDeleteKeyAfterAddingAnItemDeletesTheItemInsteadOfTheGroup() throws {
      let app = try openMailGroup(Self.styles[0])
      defer { app.close() }
      app.model.focus = .groups
      try app.pressCommand("n")
      try app.type("追加した項目")
      try app.press(KeyCode.tab, characters: "\t")
      try app.type("値")
      try app.press(KeyCode.return, characters: "\r")
      #expect(app.model.selectedRow?.name == "追加した項目")
      try app.expectDisplayMatchesRedraw("グループの一覧から項目を追加")

      try app.press(KeyCode.delete, .command)
      #expect(app.model.groups.map(\.name) == ["メール", "仕事"])
      #expect(app.model.rows.map(\.name) == ["一", "二", "三", "四", "五"])
    }

    @Test func theKeysStayOnTheGroupsAfterAddingNothing() throws {
      let app = try openMailGroup(Self.styles[0])
      defer { app.close() }
      app.model.focus = .groups
      try app.pressCommand("n")
      try app.press(KeyCode.return, characters: "\r")
      #expect(app.model.editing == nil)
      #expect(app.model.focus == .groups)
    }

    @Test func theKeysStayOnTheGroupsAfterClickingAnotherGroupWhileAddingAnItem() throws {
      let app = try openMailGroup(Self.styles[0])
      defer { app.close() }
      let work = try #require(app.model.scopes.firstIndex { app.model.groups.last.map { .group($0.id) } == $0 })
      app.model.focus = .groups
      try app.pressCommand("n")
      try app.type("追加した項目")
      try app.press(KeyCode.tab, characters: "\t")
      try app.type("値")
      try app.click(app.groups, row: work)
      #expect(app.model.scope == app.model.scopes[work])
      #expect(app.model.focus == .groups)
    }

    @Test func theScreenshotShowsStaleDrawing() throws {
      final class Square: NSView {
        var color = NSColor.red
        override func draw(_ dirtyRect: NSRect) {
          color.setFill()
          bounds.fill()
        }
      }
      let app = try openMailGroup(Self.styles[0])
      defer { app.close() }
      let square = Square(frame: NSRect(x: 300, y: 100, width: 100, height: 100))
      app.controller.view.addSubview(square)
      let before = try app.capture().color(x: 350, y: 310)
      square.color = .blue
      #expect(try app.capture().color(x: 350, y: 310) == before)
      square.needsDisplay = true
      #expect(try app.capture().color(x: 350, y: 310) != before)
    }

    @Test(arguments: styles)
    func clickingItemsMovesTheHighlight(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      for row in [4, 3, 2, 1, 0, 3] {
        try app.click(app.items, row: row)
        #expect(app.model.selectedIDs == [app.model.rows[row].id])
        #expect(try app.highlightedRows() == [row])
        try app.expectDisplayMatchesRedraw("\(row + 1) 番目をクリック")
      }
    }

    /// 画像を比べると一覧が作り直されて描き残しが消えるため、続けて操作した後に 1 回だけ比べる。
    @Test(arguments: styles)
    func clickingItemsInARowLeavesOneHighlight(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      for row in [4, 3, 2, 1] { try app.click(app.items, row: row) }
      #expect(try app.highlightedRows() == [1])
      try app.expectDisplayMatchesRedraw("5・4・3・2 番目を続けてクリック")
    }

    @Test(arguments: styles)
    func arrowKeysMoveTheHighlight(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      for (key, row) in [(KeyCode.down, 1), (KeyCode.down, 2), (KeyCode.up, 1)] {
        try app.press(key)
        #expect(app.model.selectedIDs == [app.model.rows[row].id])
        #expect(try app.highlightedRows() == [row])
        try app.expectDisplayMatchesRedraw("矢印で \(row + 1) 番目へ移動")
      }
    }

    @Test(arguments: styles)
    func multipleSelectionHighlightsEverySelectedItem(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      func selectedRows() -> [Int] { app.model.rows.indices.filter { app.model.selectedIDs.contains(app.model.rows[$0].id) } }
      try app.click(app.items, row: 1)
      try app.click(app.items, row: 3, flags: .shift)
      #expect(selectedRows() == [1, 2, 3])
      #expect(try app.highlightedRows() == [1, 2, 3])
      try app.expectDisplayMatchesRedraw("⇧ を押してクリック")
      try app.click(app.items, row: 2, flags: .command)
      #expect(selectedRows() == [1, 3])
      #expect(try app.highlightedRows() == [1, 3])
      try app.expectDisplayMatchesRedraw("⌘ を押してクリック")
      try app.press(KeyCode.up, .option)
      #expect(app.model.cursorID == app.model.rows[1].id)
      #expect(selectedRows() == [1, 3])
      try app.expectDisplayMatchesRedraw("⌥↑ で枠だけを移動")
      try app.click(app.items, row: 0)
      #expect(selectedRows() == [0])
      try app.expectDisplayMatchesRedraw("1 件だけの選択に戻す")
    }

    @Test(arguments: styles)
    func clickingGroupsMovesTheHighlight(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      for (row, scope) in [(2, app.model.groups[1].id), (1, mail.id)] {
        try app.click(app.groups, row: row)
        #expect(app.model.scope == .group(scope))
        try app.expectDisplayMatchesRedraw("左の \(row + 1) 番目をクリック")
      }
      try app.click(app.groups, row: 0)
      #expect(app.model.scope == .all)
      try app.expectDisplayMatchesRedraw("「すべて」をクリック")
      // 0 番目はグループの見出し
      for row in [5, 2] {
        try app.click(app.items, row: row)
        #expect(try app.highlightedRows() == [row])
        try app.expectDisplayMatchesRedraw("「すべて」の項目をクリック")
      }
    }

    @Test(arguments: styles)
    func tabMovesTheHighlightColorBetweenTheLists(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      var visited: Set<Focus> = [app.model.focus]
      for _ in 0..<3 {
        try app.press(KeyCode.tab)
        visited.insert(app.model.focus)
        try app.expectDisplayMatchesRedraw("Tab で移動")
      }
      #expect(visited == [.search, .items, .groups])
      app.model.focus = .groups
      try app.press(KeyCode.down)
      #expect(app.model.scope != .group(mail.id))
      try app.expectDisplayMatchesRedraw("左の一覧で ↓")
    }

    @Test(arguments: styles)
    func arrowKeysMoveTheHighlightInTheActionList(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      try app.pressCommand("k")
      #expect(app.controller.isPickerOpen)
      try app.expectDisplayMatchesRedraw("⌘K で操作の一覧を開く")
      for key in [KeyCode.down, KeyCode.down, KeyCode.up] {
        let before = try app.capture()
        try app.press(key)
        #expect(try app.capture().difference(from: before, ignoring: nil) != nil)
        try app.expectDisplayMatchesRedraw("操作の一覧で矢印")
      }
      try app.press(KeyCode.escape)
      #expect(!app.controller.isPickerOpen)
      try app.expectDisplayMatchesRedraw("操作の一覧を閉じる")
    }

    @Test(arguments: styles)
    func doubleClickEditsAndReturnSaves(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      let id = app.model.rows[2].id
      try app.doubleClick(app.items, row: 2)
      #expect(app.model.editing == .item(id, .name))
      try app.expectDisplayMatchesRedraw("ダブルクリックで編集を始める")
      try app.type("新しい名前")
      try app.press(KeyCode.return)
      #expect(app.model.editing == nil)
      #expect(try store.item(id)?.name.contains("新しい名前") == true)
      try app.expectDisplayMatchesRedraw("Return で保存")
      try app.click(app.items, row: 1)
      #expect(try app.highlightedRows() == [1])
      try app.expectDisplayMatchesRedraw("保存の後に別の項目をクリック")
    }

    @Test(arguments: styles)
    func deletingAndUndoingKeepTheHighlight(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      try app.click(app.items, row: 3)
      try app.press(KeyCode.delete, .command)
      #expect(app.model.rows.count == 4)
      try app.expectDisplayMatchesRedraw("⌘⌫ で削除")
      try app.pressCommand("z")
      #expect(app.model.rows.count == 5)
      try app.expectDisplayMatchesRedraw("⌘Z で戻す")
    }

    @Test(arguments: styles)
    func searchingNarrowsTheItems(style: Copemane.WindowStyle) throws {
      let app = try openMailGroup(style)
      defer { app.close() }
      app.controller.moveFirstResponder()
      try app.type("四")
      #expect(app.model.rows.map(\.name) == ["四"])
      try app.expectDisplayMatchesRedraw("検索で絞り込む")
      try #require(app.window.firstResponder as? NSTextView).deleteBackward(nil)
      #expect(app.model.rows.count == 5)
      try app.expectDisplayMatchesRedraw("検索を消す")
    }
  }
}
