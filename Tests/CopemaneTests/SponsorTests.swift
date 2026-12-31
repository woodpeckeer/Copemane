import AppKit
import Testing
@testable import Copemane

@MainActor
struct SponsorReminderTests {
  private let defaults = MemoryDefaults()
  private var reminder: SponsorReminder { SponsorReminder(defaults: defaults) }
  private let day: TimeInterval = 24 * 60 * 60

  private func copy(times: Int) { for _ in 0..<times { reminder.countCopy() } }

  @Test func asksFromTheThirtiethCopy() {
    #expect(!reminder.canAsk(at: .now))
    copy(times: 29)
    #expect(!reminder.canAsk(at: .now))
    copy(times: 1)
    #expect(reminder.canAsk(at: .now))
    copy(times: 5)
    #expect(reminder.canAsk(at: .now))
  }

  @Test func askingLaterWaitsNinetyDays() {
    copy(times: 30)
    let now = Date.now
    reminder.askAgainLater(after: now)
    #expect(!reminder.canAsk(at: now))
    #expect(!reminder.canAsk(at: now + 90 * day - 1))
    #expect(reminder.canAsk(at: now + 90 * day))
  }

  @Test func neverAskingAgainLastsForever() {
    copy(times: 30)
    reminder.neverAskAgain()
    copy(times: 30)
    #expect(!reminder.canAsk(at: .now + 10000 * day))
  }
}

extension AppEventTests {
  @MainActor
  @Suite(.serialized) struct SponsorPromptTests {
    @MainActor private final class Screen {
      let defaults = MemoryDefaults()
      var isMainPanelOpen = false
      var browserOpens = true
      var pageOpens = 0
      var shownCount = 0
      private(set) lazy var reminder = SponsorReminder(defaults: defaults)
      private(set) lazy var prompt = SponsorPrompt(
        reminder: reminder, delay: 0.1, isMainPanelOpen: { [unowned self] in isMainPanelOpen },
        openBrowser: { [unowned self] in
          pageOpens += 1
          return browserOpens
        },
        showPanel: { [unowned self] panel in
          shownCount += 1
          panel.show(in: Self.area)
        })
      static let area = NSRect(x: -4000, y: -4000, width: 1000, height: 800)

      func copyAndClose() {
        prompt.didCopy()
        prompt.didCloseMainPanel()
      }

      func makeDue() { for _ in 0..<SponsorReminder.copiesBeforeFirstAsk { reminder.countCopy() } }

      func show(at date: Date = .now) throws -> SponsorPanel {
        prompt.askIfPossible(at: date)
        return try #require(prompt.panel)
      }
    }

    private let later = Date.now + 91 * 24 * 60 * 60

    private func buttons(in panel: NSPanel) -> [NSButton] {
      func find(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(find) }
      return panel.contentView.map(find) ?? []
    }

    private func button(_ key: String, in panel: NSPanel) throws -> NSButton {
      try #require(buttons(in: panel).first { $0.title == L10n.text(key) })
    }

    private func press(_ code: UInt16, _ characters: String = "", in panel: NSPanel) throws {
      panel.sendEvent(try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: panel.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
        isARepeat: false, keyCode: code)))
    }

    @Test func closingTheMainPanelAfterTheThirtiethCopyAsksOnce() async throws {
      let screen = Screen()
      for _ in 0..<29 { screen.copyAndClose() }
      try await Task.sleep(for: .seconds(0.5))
      #expect(screen.shownCount == 0)

      screen.prompt.didCopy()
      try await Task.sleep(for: .seconds(0.5))
      #expect(screen.shownCount == 0)

      for _ in 0..<2 { screen.prompt.didCloseMainPanel() }
      screen.copyAndClose()
      #expect(screen.shownCount == 0)
      try await waitUntil { screen.shownCount > 0 }
      try await Task.sleep(for: .seconds(0.5))
      #expect(screen.shownCount == 1)
      screen.prompt.panel?.close()
    }

    @Test func nothingIsShownWhileTheMainPanelIsReopenedOrWhenNothingWasCopied() async throws {
      let screen = Screen()
      screen.makeDue()
      screen.prompt.didCloseMainPanel()
      try await Task.sleep(for: .seconds(0.5))
      #expect(screen.shownCount == 0)

      screen.copyAndClose()
      screen.isMainPanelOpen = true
      try await Task.sleep(for: .seconds(0.5))
      #expect(screen.shownCount == 0)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
      for _ in 0..<100 where !condition() { try await Task.sleep(for: .seconds(0.05)) }
      #expect(condition())
    }

    @Test func thePanelIsReleasedAfterItCloses() async throws {
      let screen = Screen()
      screen.makeDue()
      weak var panel: SponsorPanel?
      try autoreleasepool {
        panel = try screen.show()
        panel?.close()
      }
      try await waitUntil { panel == nil }
    }

    @Test func theNinetyDaysStartWhenThePanelCloses() throws {
      let screen = Screen()
      screen.makeDue()
      try screen.show(at: .now - 20 * 24 * 60 * 60).close()
      screen.prompt.askIfPossible(at: .now + 80 * 24 * 60 * 60)
      #expect(screen.prompt.panel == nil)
      try screen.show(at: later).close()
    }

    @Test(arguments: [false, true])
    func openingThePageFromSettingsNeverAsksAgain(isShown: Bool) throws {
      let screen = Screen()
      screen.makeDue()
      if isShown { _ = try screen.show() }
      screen.prompt.openPage()
      #expect(screen.pageOpens == 1)
      screen.prompt.askIfPossible(at: later)
      #expect(screen.prompt.panel == nil)
    }

    @Test func thePanelStaysWhenThePageCannotBeOpened() throws {
      let screen = Screen()
      screen.browserOpens = false
      screen.makeDue()
      let panel = try screen.show()
      try button("sponsor.open", in: panel).performClick(nil)
      #expect(screen.prompt.panel === panel)
      panel.close()
      try screen.show(at: later).close()
    }

    @Test func closingWithoutTheCheckmarkAsksAgainAfterNinetyDays() throws {
      let screen = Screen()
      screen.makeDue()
      try button("menu.close", in: try screen.show()).performClick(nil)
      #expect(screen.prompt.panel == nil)
      screen.prompt.askIfPossible(at: .now)
      #expect(screen.prompt.panel == nil)
      try screen.show(at: later).close()
      #expect(screen.pageOpens == 0)
    }

    @Test(arguments: ["button", "escape", "titleBar"])
    func closingWithTheCheckmarkNeverAsksAgain(way: String) throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      try button("sponsor.hide", in: panel).performClick(nil)
      switch way {
      case "button": try button("menu.close", in: panel).performClick(nil)
      case "escape": try press(KeyCode.escape, "\u{1b}", in: panel)
      default: panel.performClose(nil)
      }
      #expect(screen.prompt.panel == nil)
      screen.prompt.askIfPossible(at: later)
      #expect(screen.prompt.panel == nil)
    }

    @Test func removingTheCheckmarkBeforeClosingAsksAgain() throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      for _ in 0..<2 { try button("sponsor.hide", in: panel).performClick(nil) }
      panel.close()
      try screen.show(at: later).close()
    }

    @Test func openingThePageClosesThePanelAndNeverAsksAgain() throws {
      let screen = Screen()
      screen.makeDue()
      try button("sponsor.open", in: try screen.show()).performClick(nil)
      #expect(screen.pageOpens == 1)
      #expect(screen.prompt.panel == nil)
      screen.prompt.askIfPossible(at: later)
      #expect(screen.prompt.panel == nil)
    }

    @Test func thePanelDoesNotTakeTheKeyboardWhenShown() throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      defer { panel.close() }
      #expect(panel.isVisible)
      #expect(!panel.isKeyWindow)
      #expect(panel.styleMask.contains(.nonactivatingPanel))
      #expect(!panel.canBecomeKey)
      #expect(panel.frame.maxX == Screen.area.maxX - 20)
      #expect(panel.frame.maxY == Screen.area.maxY - 20)
    }

    @Test func theFirstClickReachesTheButtonsWithoutTheKeyboardFocus() throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      defer { panel.close() }
      for button in buttons(in: panel) { #expect(button.acceptsFirstMouse(for: nil), "\(button.title)") }
    }

    @Test func onlyAClickLetsThePanelTakeTheKeyboard() throws {
      // 画面に出すと、テスト中の Mac のキー入力を受け取ってしまう。
      let panel = SponsorPanel(openPage: {}, onClose: { _ in })
      #expect(!panel.canBecomeKey)
      panel.sendEvent(try #require(NSEvent.mouseEvent(
        with: .leftMouseDown, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
      #expect(panel.canBecomeKey)
      panel.resignKey()
      #expect(!panel.canBecomeKey)
    }

    @Test func theCheckboxIsAtTheBottomLeftAndTheButtonsAtTheBottomRight() throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      defer { panel.close() }
      panel.layoutIfNeeded()
      let frames = try ["sponsor.hide", "menu.close", "sponsor.open"].map { key in
        let button = try button(key, in: panel)
        #expect(button.frame.width >= button.fittingSize.width, "\(key) の文字が切れる")
        return button.convert(button.bounds, to: nil)
      }
      #expect(frames[0].minX < 30)
      #expect(frames[0].maxX < frames[1].minX)
      #expect(frames[1].maxX < frames[2].minX)
      #expect(frames[2].maxX > panel.frame.width - 30)
      #expect(frames.allSatisfy { $0.minY < 40 })
    }

    @Test func theReturnKeyDoesNothingAndTheTabKeyMovesTheFocusToTheRight() throws {
      let screen = Screen()
      screen.makeDue()
      let panel = try screen.show()
      defer { panel.close() }
      try press(KeyCode.return, "\r", in: panel)
      #expect(screen.pageOpens == 0)
      #expect(panel.isVisible)

      var visited: [String] = []
      for _ in 0..<4 {
        try press(KeyCode.tab, "\t", in: panel)
        visited.append((panel.firstResponder as? NSButton)?.title ?? "none")
      }
      #expect(visited == ["sponsor.hide", "menu.close", "sponsor.open", "sponsor.hide"].map { L10n.text($0) })
      try press(KeyCode.space, " ", in: panel)
      #expect(try button("sponsor.hide", in: panel).state == .on)
    }
  }
}
