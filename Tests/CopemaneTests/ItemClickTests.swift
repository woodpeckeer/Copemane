import AppKit
import CopemaneCore
import Testing
@testable import Copemane

extension AppEventTests {
  /// 右の一覧に、押す・離すのイベントを本物の順に送る。
  @MainActor
  @Suite(.serialized) struct ItemClickTests {
    let model: MainModel
    let controller: MainViewController
    let window: NSWindow
    let ids: [Int64]
    var table: FocusableTableView { controller.items.table }

    init() throws {
      let store = try Store.inMemory()
      let group = try store.addGroup(name: "メール", icon: "envelope")
      for name in ["一", "二", "三"] { _ = try store.addItem(name: name, body: name, to: group.id) }
      model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .withUniqueName())
      controller = MainViewController(model: model, palette: nil)
      // 表示していないウインドウの一覧は、クリックを受け付けない。
      window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 460), styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = controller.view
      window.alphaValue = 0
      window.setFrameOrigin(NSPoint(x: -3000, y: -3000))
      window.orderFrontRegardless()
      model.resetForOpening()
      model.select(scope: .group(group.id))
      controller.view.layoutSubtreeIfNeeded()
      ids = model.rows.map(\.id)
      let frame = window.frame
      try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(frame) })
    }

    /// 行の名前の位置
    private func namePoint(row: Int) -> NSPoint { NSPoint(x: ItemCell.leading + 5, y: table.rect(ofRow: row).midY) }

    /// seconds は、最初のクリックからの秒数
    private func press(_ point: NSPoint, clickCount: Int, after seconds: TimeInterval = 0, flags: NSEvent.ModifierFlags = []) {
      let location = table.convert(point, to: nil), number = window.windowNumber
      func processEvents(within limit: TimeInterval) {
        while let next = NSApp.nextEvent(matching: .any, until: .now + limit, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
      }
      processEvents(within: 0.01)
      // ランループの外で投入すると、続きが実行されないまま試験が成功になる。
      RunLoop.main.perform {
        MainActor.assumeIsolated {
          for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
              with: type, location: location, modifierFlags: flags, timestamp: 1000 + seconds,
              windowNumber: number, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1)
            else { return }
            NSApp.postEvent(event, atStart: false)
          }
        }
      }
      processEvents(within: 0.05)
      controller.view.layoutSubtreeIfNeeded()
    }

    @Test func theFirstClickSelectsAndTheSecondEdits() {
      defer { window.close() }
      press(namePoint(row: 1), clickCount: 1)
      #expect(model.selectedIDs == [ids[1]])
      #expect(model.editing == nil)
      press(namePoint(row: 1), clickCount: 2, after: 0.1)
      #expect(model.editing == .item(ids[1], .name))
    }

    @Test func theFirstClickedRowIsEditedEvenIfTheRowsMove() {
      defer { window.close() }
      model.perform(.editName)
      controller.view.layoutSubtreeIfNeeded()
      let point = namePoint(row: 1)
      press(point, clickCount: 1)
      #expect(model.editing == nil)
      #expect(table.row(at: point) == 2)
      press(point, clickCount: 2, after: 0.1)
      #expect(model.editing == .item(ids[1], .name))
    }

    /// 操作の一覧（⌘K）を 1 回目で閉じると、項目の一覧には 2 回目だけが届く。
    @Test func aSecondClickWithoutTheFirstOnlySelects() {
      defer { window.close() }
      press(namePoint(row: 0), clickCount: 1)
      press(namePoint(row: 1), clickCount: 2, after: NSEvent.doubleClickInterval + 1)
      #expect(model.editing == nil)
      #expect(model.selectedIDs == [ids[1]])
    }

    @Test func aSecondClickWithCommandDoesNotEdit() {
      defer { window.close() }
      press(namePoint(row: 1), clickCount: 1)
      press(namePoint(row: 1), clickCount: 2, after: 0.1, flags: .command)
      #expect(model.editing == nil)
    }

    @Test func aDoubleClickWithCommandWhileEditingDoesNotReturnToTheEdit() {
      defer { window.close() }
      press(namePoint(row: 0), clickCount: 1)
      model.perform(.editName)
      controller.view.layoutSubtreeIfNeeded()
      let point = namePoint(row: 1)
      press(point, clickCount: 1, after: 0.1, flags: .command)
      press(point, clickCount: 2, after: 0.2, flags: .command)
      #expect(model.editing == nil)
    }
  }
}
