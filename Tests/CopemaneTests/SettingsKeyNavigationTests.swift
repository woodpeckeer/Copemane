import AppKit
import Combine
@testable import CopemaneCore
import KeyboardShortcuts
import SwiftUI
import Testing
@testable import Copemane

extension AppEventTests {
  @MainActor
  @Suite(.serialized) struct SettingsKeyNavigationTests {
    typealias Theme = Copemane.WindowStyle.Theme
    typealias Brightness = Copemane.WindowStyle.Brightness

    init() {
      object_setClass(NSApplication.shared, Application.self)
      // 実際の保存場所を調べさせないため
      UserDefaults.standard.register(defaults: ["dataFolder": FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path])
    }

    // MARK: - 移る順

    static let allParts = [
      "shortcut", "login", "theme:simple", "brightness", "limit", "imageLimit", "universal",
      "remove#0", "remove#1", "add", "import", "restore", "showFiles", "sponsor",
    ]

    @Test func tabVisitsEveryPartFromTopToBottomAndWrapsToTheFirst() async throws {
      try await onSettings { screen in
        try screen.focus("shortcut")
        try await wait()
        var visited = [screen.focused]
        for _ in Self.allParts {
          try await screen.press(.tab)
          visited.append(screen.focused)
        }
        #expect(visited == Self.allParts + ["shortcut"])
      }
    }

    @Test func shiftTabVisitsEveryPartInReverseAndWrapsToTheLast() async throws {
      try await onSettings { screen in
        try screen.focus("shortcut")
        try await wait()
        var visited = [screen.focused]
        for _ in Self.allParts {
          try await screen.press(.tab, .shift)
          visited.append(screen.focused)
        }
        #expect(visited == ["shortcut"] + Self.allParts.reversed())
      }
    }

    @Test(arguments: [("sponsor", false, "shortcut"), ("shortcut", true, "sponsor")])
    func tabAtEitherEndWrapsAround(start: String, backwards: Bool, expected: String) async throws {
      try await onSettings { screen in
        try screen.focus(start)
        try await wait()
        try await screen.press(.tab, backwards ? .shift : [])
        #expect(screen.focused == expected)
      }
    }

    @Test(arguments: [(false, "login"), (true, "sponsor")])
    func theShortcutFieldCanBeLeftWithoutChangingTheShortcut(backwards: Bool, expected: String) async throws {
      let before = KeyboardShortcuts.getShortcut(for: .toggle)
      try await onSettings { screen in
        try screen.focus("shortcut")
        try await wait()
        try await screen.press(.tab, backwards ? .shift : [])
        #expect(screen.focused == expected)
      }
      #expect(KeyboardShortcuts.getShortcut(for: .toggle) == before)
    }

    @Test(arguments: [NSEvent.ModifierFlags(), .shift])
    func leavingTheShortcutFieldStopsRecording(flags: NSEvent.ModifierFlags) async throws {
      try await onSettings { screen in
        var recording: [Bool] = []
        let name = Notification.Name("KeyboardShortcuts_recorderActiveStatusDidChange")
        let observer = NotificationCenter.default.publisher(for: name).sink { note in
          recording += note.userInfo?.values.compactMap { $0 as? Bool } ?? []
        }
        defer { observer.cancel() }
        try screen.focus("shortcut")
        try await wait()
        try #require(recording.last == true, "記録が始まらない")
        try await screen.press(.tab, flags)
        #expect(recording.last == false)
      }
    }

    @Test func openingPutsTheFocusOnTheLoginSwitchWithoutStartingToRecord() async throws {
      try await onSettings { screen in
        for opening in 1...2 {
          #expect(screen.focused == "login", "\(opening) 回目")
          let recorder = try #require(try screen.part("shortcut") as? NSControl)
          #expect(recorder.currentEditor() == nil, "\(opening) 回目")
          screen.window.close()
          screen.controller.open { _ in }
          try await wait()
        }
      }
    }

    @Test func displayingTheWindowPutsTheFocusOnTheLoginSwitchOnlyWhenItOpens() async throws {
      try await onSettings(prepared: false) { screen in
        @MainActor func display(_ window: NSWindow) {
          window.alphaValue = 0
          window.setFrameOrigin(NSPoint(x: -3000, y: -3000))
          window.orderFrontRegardless()
        }
        for opening in 1...2 {
          screen.controller.open(display: display)
          try await wait()
          try #require(screen.window.isVisible)
          #expect(screen.focused == "login", "\(opening) 回目")
          #expect(screen.settings.rules.limit == 200, "\(opening) 回目")

          try screen.focus("universal")
          screen.controller.open(display: display)
          try await wait()
          #expect(screen.focused == "universal", "\(opening) 回目")
          screen.window.close()
        }
      }
    }

    @Test func partsThatDoNotExistAreSkipped() async throws {
      let expected = ["shortcut", "login", "theme:simple", "brightness", "limit", "imageLimit", "universal", "add", "import", "showFiles", "sponsor"]
      try await onSettings(apps: [], backups: []) { screen in
        try screen.focus("shortcut")
        try await wait()
        var visited = [screen.focused]
        for _ in expected {
          try await screen.press(.tab)
          visited.append(screen.focused)
        }
        #expect(visited == expected + ["shortcut"])
      }
    }

    // MARK: - フォーカスを失った後

    @Test func tabAfterLosingTheFocusContinuesFromTheLastFocusedPart() async throws {
      try await onSettings { screen in
        try screen.focus("login")
        try await screen.press(.tab)
        try #require(screen.focused == "theme:simple", "Tab で配色に移らない")
        screen.window.makeFirstResponder(nil)
        try await wait()
        try await screen.press(.tab)
        #expect(screen.focused == "brightness")
      }
    }

    @Test func tabAfterTheWindowLosesTheKeyStatusContinuesFromTheLastFocusedPart() async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        try await wait()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: screen.window)
        try await wait()
        try #require(!SettingsKeyNavigationTests.allParts.contains(screen.focused), "フォーカスが外れない")
        try await screen.press(.tab)
        #expect(screen.focused == "remove#0")
      }
    }

    @Test(arguments: [(false, "shortcut"), (true, "sponsor")])
    func tabWithNoEarlierFocusStartsFromAnEnd(backwards: Bool, expected: String) async throws {
      // フォーカスの無いウインドウ
      try await onSettings(prepared: false) { screen in
        screen.window.makeFirstResponder(nil)
        try await wait()
        try await screen.press(.tab, backwards ? .shift : [])
        #expect(screen.focused == expected)
      }
    }

    @Test func withoutFocusSpaceAndArrowsDoNothingAndShiftTabGoesBeforeTheLastFocusedPart() async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        for expected in ["remove#0", "remove#1", "add", "import", "restore", "showFiles", "sponsor"] {
          try await screen.press(.tab)
          try #require(screen.focused == expected, "Tab で順に移らない")
        }
        screen.window.makeFirstResponder(nil)
        try await wait()
        let rules = screen.settings.rules, style = screen.settings.style
        for key in [SettingsKey.space, .down, .up] {
          try await screen.press(key)
          #expect(screen.focused == "none")
        }
        #expect(screen.calls == Calls())
        #expect(screen.settings.rules == rules)
        #expect(screen.settings.style == style)
        try await screen.press(.tab, .shift)
        #expect(screen.focused == "showFiles")
      }
    }

    @Test func tabGoesOnFromTheAddButtonAfterTheListGrowsAndTheFocusIsLost() async throws {
      try await onSettings(apps: ["com.example.a"]) { screen in
        try screen.focus("universal")
        for expected in ["remove#0", "add"] {
          try await screen.press(.tab)
          try #require(screen.focused == expected, "Tab で順に移らない")
        }
        screen.settings.rules.ignoredApps.formUnion(["com.example.b", "com.example.c"])
        try await wait()
        screen.window.makeFirstResponder(nil)
        try await wait()
        try await screen.press(.tab)
        #expect(screen.focused == "import")
      }
    }

    @Test func rebuildingTheScreenDoesNotMakeKeysActTwice() async throws {
      try await onSettings { screen in
        for _ in 0..<3 {
          screen.controller.open { _ in }
          try await wait()
        }
        screen.window.close()
        screen.controller.open { _ in }
        try await wait()
        try screen.focus("login")
        try await screen.press(.tab)
        #expect(screen.focused == "theme:simple")
        try screen.focus("showFiles")
        try await screen.press(.space)
        #expect(screen.calls == Calls(shows: 1))
      }
    }

    // MARK: - 受け取るキー

    @Test(arguments: [NSEvent.ModifierFlags(), .shift, .capsLock])
    func tabIsTaken(flags: NSEvent.ModifierFlags) async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        #expect(screen.window.keyNavigation.handle(try screen.event(.tab, flags)))
      }
    }

    @Test func holdingTabKeepsMovingOnePartAtATime() async throws {
      try await onSettings { screen in
        try screen.focus("remove#0")
        var visited: [String] = []
        for _ in 0..<3 {
          try await screen.press(.tab, repeating: true)
          visited.append(screen.focused)
        }
        #expect(visited == ["remove#1", "add", "import"])
      }
    }

    @Test(arguments: [NSEvent.ModifierFlags(), .capsLock])
    func spaceOnASwitchIsTakenAndTogglesIt(flags: NSEvent.ModifierFlags) async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        #expect(screen.window.keyNavigation.handle(try screen.event(.space, flags)))
        try await wait()
        #expect(screen.settings.rules.recordsUniversalClipboard == false)
      }
    }

    @Test func capsLockDoesNotStopTab() async throws {
      try await onSettings { screen in
        try screen.focus("login")
        try await screen.press(.tab, .capsLock)
        #expect(screen.focused == "theme:simple")
      }
    }

    nonisolated static let modified: [(SettingsKey, NSEvent.ModifierFlags)] =
      [NSEvent.ModifierFlags.command, .control, .option, [.command, .shift], [.control, .shift]].map { (SettingsKey.tab, $0) }
      + [NSEvent.ModifierFlags.command, .control, .option, .shift].map { (SettingsKey.space, $0) }

    @Test(arguments: modified)
    func tabAndSpaceWithAModifierAreNotTaken(key: SettingsKey, flags: NSEvent.ModifierFlags) async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        #expect(!screen.window.keyNavigation.handle(try screen.event(key, flags)))
        try await wait()
        #expect(screen.focused == "universal")
        #expect(screen.settings.rules.recordsUniversalClipboard)
      }
    }

    @Test(arguments: [SettingsKey.down, .up], [NSEvent.ModifierFlags.command, .control, .option, .shift])
    func arrowsWithAModifierDoNotOpenAMenu(key: SettingsKey, flags: NSEvent.ModifierFlags) async throws {
      try await onPopUp { screen, popUp in
        #expect(!screen.window.keyNavigation.handle(try screen.event(key, flags)))
        try await wait()
        #expect(popUp.opens == 0)
      }
    }

    enum OtherWindow: CaseIterable { case plain, panel, clipboard }

    @Test(arguments: OtherWindow.allCases, [SettingsKey.tab, .space, .down])
    func keysForAnotherWindowAreNotTaken(kind: OtherWindow, key: SettingsKey) async throws {
      let model = MainModel(store: try Store.inMemory(), writer: ClipboardWriter(), pasteboard: .withUniqueName())
      let clipboard = PanelController(model: model, defaults: MemoryDefaults())
      let other: NSWindow = switch kind {
      case .plain: NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
      case .panel: NSPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
      case .clipboard: try #require(clipboard.controller.view.window)
      }
      other.isReleasedWhenClosed = false
      try await onSettings { screen in
        try screen.focus("universal")
        let event = try screen.event(key, window: other)
        try #require(event.window === other)
        #expect(!screen.window.keyNavigation.handle(event))
        #expect(sendThroughApp(event))
        try await wait()
        #expect(screen.focused == "universal")
        #expect(screen.settings.rules.recordsUniversalClipboard)
      }
    }

    // MARK: - 押す操作

    @Test func spaceTogglesASwitchOncePerPressAndSavesIt() async throws {
      try await onSettings { screen in
        try screen.focus("universal")
        try await screen.press(.space)
        #expect(screen.settings.rules.recordsUniversalClipboard == false)
        #expect(screen.defaults.object(forKey: "recordsUniversalClipboard") as? Bool == false)
        for _ in 0..<3 { try await screen.press(.space, repeating: true) }
        #expect(screen.settings.rules.recordsUniversalClipboard == false)
        try await screen.press(.space)
        #expect(screen.settings.rules.recordsUniversalClipboard)
        #expect(screen.focused == "universal")
      }
    }

    @Test(arguments: [("import", Calls(imports: 1)), ("showFiles", Calls(shows: 1)), ("sponsor", Calls(sponsors: 1))])
    func spaceRunsAButtonOnceEvenWhenHeldDown(name: String, expected: Calls) async throws {
      try await onSettings { screen in
        try screen.focus(name)
        try await screen.press(.space)
        for _ in 0..<3 { try await screen.press(.space, repeating: true) }
        #expect(screen.calls == expected)
      }
    }

    @Test(arguments: [SettingsKey.space, .down, .up])
    func spaceAndArrowsOpenAMenuOncePerPress(key: SettingsKey) async throws {
      try await onPopUp { screen, popUp in
        #expect(screen.window.keyNavigation.handle(try screen.event(key)))
        try await wait()
        #expect(popUp.opens == 1)
        popUp.opens = 0
        try await screen.press(key)
        #expect(popUp.opens == 1)
        for _ in 0..<3 { try await screen.press(key, repeating: true) }
        #expect(popUp.opens == 1)
      }
    }

    @Test(arguments: ["remove#0", "import", "showFiles", "universal", "theme:drawer"])
    func returnDoesNothing(name: String) async throws {
      try await onSettings { screen in
        try screen.focus(name)
        let rules = screen.settings.rules, style = screen.settings.style
        try await screen.press(.return)
        #expect(screen.calls == Calls())
        #expect(screen.settings.rules == rules)
        #expect(screen.settings.style == style)
      }
    }

    @Test func returnDoesNotOpenAClosedMenu() async throws {
      try await onPopUp { screen, popUp in
        try await screen.press(.return)
        #expect(popUp.opens == 0)
      }
    }

    @Test(arguments: [SettingsKey.space, .down, .up])
    func theShortcutFieldKeepsSpaceAndArrows(key: SettingsKey) async throws {
      try await onSettings { screen in
        try screen.focus("shortcut")
        try await wait()
        // 実際に送ると、矢印がショートカットになる
        #expect(!screen.window.keyNavigation.handle(try screen.event(key)))
        #expect(screen.focused == "shortcut")
      }
    }

    // MARK: - 記録しないアプリの削除

    @Test func spaceRemovesOneAppAndMovesToTheNextRemoveButton() async throws {
      try await onSettings(apps: ["com.example.a", "com.example.b", "com.example.c"]) { screen in
        try screen.focus("remove#0")
        try await screen.press(.space)
        #expect(screen.settings.rules.ignoredApps == ["com.example.b", "com.example.c"])
        #expect(screen.focused == "remove#0")
        for _ in 0..<3 { try await screen.press(.space, repeating: true) }
        #expect(screen.settings.rules.ignoredApps == ["com.example.b", "com.example.c"])
      }
    }

    @Test(arguments: [(["com.example.a", "com.example.b", "com.example.c"], 1, "remove#1"), (["com.example.a", "com.example.b"], 1, "add"), (["com.example.a"], 0, "add")])
    func afterRemovingTheFocusMovesToWhatTookItsPlace(apps: [String], row: Int, expected: String) async throws {
      try await onSettings(apps: apps) { screen in
        try screen.focus("remove#\(row)")
        try await screen.press(.space)
        var left = apps
        left.remove(at: row)
        #expect(screen.settings.rules.ignoredApps == Set(left))
        #expect(screen.focused == expected)
      }
    }

    @Test(arguments: [(SettingsKey.tab, NSEvent.ModifierFlags(), "remove#1"), (.tab, .shift, "remove#0")])
    func tabAfterClickingRemoveGoesToTheNeighbourOfTheRemovedApp(key: SettingsKey, flags: NSEvent.ModifierFlags, expected: String) async throws {
      try await onSettings(apps: ["com.example.a", "com.example.b", "com.example.c", "com.example.d"]) { screen in
        try screen.focus("remove#2")
        for row in [0, 1] {
          try #require(try screen.part("remove#\(row)") as? NSButton).performClick(nil)
          try await wait()
        }
        #expect(screen.settings.rules.ignoredApps == ["com.example.b", "com.example.d"])
        try await screen.press(key, flags)
        #expect(screen.focused == expected)
      }
    }

    @Test func clickingRemoveKeepsTheNumberBeingTyped() async throws {
      try await onSettings { screen in
        let editor = try await screen.retype("345", into: "limit")
        try #require(try screen.part("remove#0") as? NSButton).performClick(nil)
        try await wait()
        #expect(screen.settings.rules.ignoredApps == ["com.example.b"])
        #expect(screen.focused == "limit")
        #expect(editor.string == "345")
        #expect(screen.settings.rules.limit == 200)
      }
    }

    // MARK: - メニューと配色

    @Test func theBrightnessMenuSavesTheChoiceAndFollowsOutsideChanges() async throws {
      try await onSettings { screen in
        let menu = try #require(try screen.part("brightness") as? NSPopUpButton)
        func title(_ brightness: Brightness) -> String { L10n.text("settings.brightness.\(brightness.rawValue)") }
        #expect(menu.itemTitles == Brightness.allCases.map(title))
        #expect(menu.titleOfSelectedItem == title(.system))
        for brightness in [Brightness.dark, .light, .system] {
          try choose(title(brightness), in: menu)
          try await wait()
          #expect(screen.settings.style.brightness == brightness)
          #expect(screen.defaults.object(forKey: "windowBrightness") as? String == brightness.rawValue)
          #expect(menu.titleOfSelectedItem == title(brightness))
        }
        for brightness in [Brightness.light, .dark] {
          screen.settings.style.brightness = brightness
          try await wait()
          #expect(menu.titleOfSelectedItem == title(brightness))
        }
      }
    }

    @Test func theRestoreMenuPassesTheFileOfTheChosenDate() async throws {
      try #require(!DataFiles().folder.path.contains("Application Support"))
      try await onSettings { screen in
        let menu = try #require(try screen.part("restore") as? NSPopUpButton)
        let dates = Self.backups.map { DataFiles().date(of: $0) }
        try #require(Set(dates).count == Self.backups.count)
        #expect(Array(menu.itemTitles.dropFirst()) == dates)
        try choose(dates[1], in: menu)
        try await wait()
        #expect(screen.calls == Calls(restored: [Self.backups[1]]))
        try choose(dates[0], in: menu)
        try await wait()
        #expect(screen.calls == Calls(restored: [Self.backups[1], Self.backups[0]]))
      }
    }

    @Test(arguments: Theme.allCases)
    func tabStopsOnlyOnTheSelectedTheme(theme: Theme) async throws {
      try await onSettings(theme: theme) { screen in
        try screen.focus("login")
        var visited: [String] = []
        for flags in [NSEvent.ModifierFlags(), [], .shift, .shift] {
          try await screen.press(.tab, flags)
          visited.append(screen.focused)
        }
        #expect(visited == ["theme:\(theme.rawValue)", "brightness", "theme:\(theme.rawValue)", "login"])
      }
    }

    @Test(arguments: [(NSEvent.ModifierFlags(), "brightness"), (.shift, "login")])
    func tabAfterClickingTheOtherThemeLeavesTheThemes(flags: NSEvent.ModifierFlags, expected: String) async throws {
      try await onSettings { screen in
        try screen.focus("theme:simple")
        try await screen.press(.right)
        try #require(screen.focused == "theme:drawer", "矢印で隣の配色に移らない")
        try #require(try screen.part("theme:simple") as? NSButton).performClick(nil)
        try await wait()
        try await screen.press(.tab, flags)
        #expect(screen.focused == expected)
      }
    }

    @Test(arguments: [(Theme.simple, SettingsKey.right), (.simple, .down), (.drawer, .left), (.drawer, .up)])
    func arrowsStillChangeTheTheme(from: Theme, key: SettingsKey) async throws {
      let to: Theme = from == .simple ? .drawer : .simple
      try await onSettings(theme: from) { screen in
        try screen.focus("theme:\(from.rawValue)")
        try await screen.press(key)
        #expect(screen.settings.style.theme == to)
        #expect(screen.focused == "theme:\(to.rawValue)")
      }
    }

    // MARK: - 数の入力欄

    @Test func spaceAndArrowsStillEditTheNumberField() async throws {
      try await onSettings { screen in
        let editor = try await screen.retype("12", into: "limit")
        editor.selectedRange = NSRange(location: 1, length: 0)
        try await screen.press(.space)
        #expect(editor.string == "1 2")
        try await screen.press(.down)
        #expect(editor.selectedRange() == NSRange(location: 3, length: 0))
        try await screen.press(.up)
        #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
        #expect(screen.focused == "limit")
      }
    }

    @Test(arguments: [(SettingsKey.tab, NSEvent.ModifierFlags()), (SettingsKey.tab, .shift), (SettingsKey.space, NSEvent.ModifierFlags())])
    func keysAreLeftToTheInputMethodWhileComposing(key: SettingsKey, flags: NSEvent.ModifierFlags) async throws {
      try await onSettings { screen in
        let editor = try await screen.retype("1", into: "limit")
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        try #require(editor.hasMarkedText())
        #expect(!screen.window.keyNavigation.handle(try screen.event(key, flags)))
        #expect(screen.focused == "limit")
        editor.unmarkText()
      }
    }

    @Test(arguments: [("limit", false, "imageLimit"), ("limit", true, "brightness"), ("imageLimit", false, "universal"), ("imageLimit", true, "limit")])
    func leavingANumberFieldSavesTheTypedValue(name: String, backwards: Bool, next: String) async throws {
      try await onSettings { screen in
        _ = try await screen.retype("345", into: name)
        try await screen.press(.tab, backwards ? .shift : [])
        #expect(screen.focused == next)
        #expect((name == "limit" ? screen.settings.rules.limit : screen.settings.imageMegabytes) == 345)
      }
    }

    @Test(arguments: [(false, "imageLimit"), (true, "brightness")])
    func leavingAnEmptyNumberFieldKeepsTheValueAndTheHistory(backwards: Bool, next: String) async throws {
      try await onSettings { screen in
        for i in 0..<3 { try screen.store.addItem(name: "", body: "\(i)", to: ItemGroup.unregisteredID, now: .now + Double(i)) }
        _ = try await screen.retype("", into: "limit")
        try await screen.press(.tab, backwards ? .shift : [])
        #expect(screen.focused == next)
        #expect(screen.settings.rules.limit == 200)
        #expect((try screen.part("limit") as? NSTextField)?.stringValue == "200")
        #expect(try screen.store.rows(in: .history, query: "").count == 3)
      }
    }

    // MARK: - ウインドウの切り替え

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")])
    func resigningKeyRevertsATypedLimitAndKeepsTheHistory(name: String, typed: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        _ = try await screen.retype(typed, into: name)
        screen.window.resignKey()
        try await wait()
        #expect(screen.limit(name) == Screen.initialLimit(name))
        #expect(try screen.historyIDs() == before)
        #expect(try screen.text(of: name) == String(Screen.initialLimit(name)))
      }
    }

    @Test(arguments: ["limit", "imageLimit"], FieldExit.allCases)
    func aLimitTypedAfterReturningToTheWindowIsSavedOrCancelledAsUsual(name: String, exit: FieldExit) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        let initial = Screen.initialLimit(name)
        for trip in 1...2 {
          _ = try await screen.retype(name == "limit" ? "5" : "10", into: name)
          screen.window.resignKey()
          try await wait()
          screen.window.becomeKey()
          try await wait()
          #expect(screen.limit(name) == initial, "\(trip) 回目")
          #expect(try screen.text(of: name) == String(initial), "\(trip) 回目")
        }
        _ = try await screen.retype("345", into: name)
        switch exit {
        case .return: try await screen.press(.return)
        case .tab: try await screen.press(.tab)
        case .close: screen.window.close()
        case .escape: try await screen.press(.escape)
        }
        try await wait()
        #expect(screen.limit(name) == (exit == .escape ? initial : 345))
        if exit == .escape { #expect(try screen.text(of: name) == String(initial)) }
        #expect(try screen.historyIDs() == before)
      }
    }

    @Test(arguments: ["limit", "imageLimit"])
    func resigningKeyWithAnEmptiedLimitShowsTheSavedNumber(name: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        _ = try await screen.retype("", into: name)
        screen.window.resignKey()
        try await wait()
        #expect(screen.limit(name) == Screen.initialLimit(name))
        #expect(try screen.historyIDs() == before)
        #expect(try screen.text(of: name) == String(Screen.initialLimit(name)))
      }
    }

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")])
    func closingAfterResigningKeyKeepsTheSavedLimit(name: String, typed: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        _ = try await screen.retype(typed, into: name)
        screen.window.resignKey()
        try await wait()
        screen.window.close()
        try await wait()
        #expect(screen.limit(name) == Screen.initialLimit(name))
        #expect(try screen.historyIDs() == before)
        screen.controller.open { _ in }
        try await wait()
        #expect(try screen.text(of: name) == String(Screen.initialLimit(name)))
      }
    }

    @Test func resigningAndBecomingKeyWithoutAFocusedFieldChangesNothing() async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        screen.window.makeFirstResponder(nil)
        try await wait()
        screen.window.resignKey()
        try await wait()
        screen.window.becomeKey()
        try await wait()
        for name in ["limit", "imageLimit"] {
          #expect(screen.limit(name) == Screen.initialLimit(name), "\(name)")
          #expect(try screen.text(of: name) == String(Screen.initialLimit(name)), "\(name)")
        }
        #expect(try screen.historyIDs() == before)
      }
    }

    @Test(arguments: ["limit", "imageLimit"], [FieldExit.return, .close])
    func returnOrClosingSavesTheTypedLimit(name: String, exit: FieldExit) async throws {
      try await onSettings { screen in
        _ = try await screen.retype("345", into: name)
        #expect(screen.limit(name) == Screen.initialLimit(name))
        if exit == .close { screen.window.close() } else { try await screen.press(.return) }
        try await wait()
        #expect(screen.limit(name) == 345)
      }
    }

    @Test(arguments: ["limit", "imageLimit"], [false, true])
    func resigningKeyWhileClosingStillSavesTheTypedLimit(name: String, composing: Bool) async throws {
      try await onSettings { screen in
        if composing { try await screen.compose("345", into: name) } else { _ = try await screen.retype("345", into: name) }
        var resigned = 0
        // 画面に出ないテストのウインドウでは、実物が閉じる途中に呼ぶ resignKey() をテストが呼ぶ。
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: screen.window, queue: nil) { _ in
          MainActor.assumeIsolated {
            resigned += 1
            screen.window.resignKey()
          }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        screen.window.close()
        try await wait()
        #expect(resigned == 1)
        #expect(screen.limit(name) == 345)
      }
    }

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")])
    func resigningKeyStillRevertsAfterTheWindowIsClosedAndReopened(name: String, typed: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        _ = try await screen.retype("345", into: name)
        screen.window.close()
        try await wait()
        try #require(screen.limit(name) == 345)
        screen.controller.open { _ in }
        try await wait()
        _ = try await screen.retype(typed, into: name)
        screen.window.resignKey()
        try await wait()
        #expect(screen.limit(name) == 345)
        #expect(try screen.historyIDs() == before)
        #expect(try screen.text(of: name) == "345")
      }
    }

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")])
    func closingAfterResigningKeyDiscardsALimitStillBeingComposed(name: String, typed: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        try await screen.compose(typed, into: name)
        screen.window.resignKey()
        try await wait()
        screen.window.close()
        try await wait()
        #expect(screen.limit(name) == Screen.initialLimit(name))
        #expect(try screen.historyIDs() == before)
      }
    }

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")])
    func leavingAFieldAfterReturningDiscardsALimitStillBeingComposed(name: String, typed: String) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        try await screen.compose(typed, into: name)
        screen.window.resignKey()
        try await wait()
        screen.window.becomeKey()
        try await wait()
        try await screen.press(.tab)
        #expect(screen.limit(name) == Screen.initialLimit(name))
        #expect(try screen.historyIDs() == before)
        #expect(try screen.text(of: name) == String(Screen.initialLimit(name)))
      }
    }

    @Test(arguments: [("limit", "5"), ("imageLimit", "10")], [false, true])
    func closingWhileDiscardingInputKeepsTheSavedLimit(field: (name: String, typed: String), composing: Bool) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        if composing { try await screen.compose(field.typed, into: field.name) } else { _ = try await screen.retype(field.typed, into: field.name) }
        screen.window.closeDiscardingInput()
        try await wait()
        #expect(screen.closed == 1)
        #expect(screen.limit(field.name) == Screen.initialLimit(field.name))
        #expect(try screen.historyIDs() == before)
        screen.controller.open { _ in }
        try await wait()
        #expect(try screen.text(of: field.name) == String(Screen.initialLimit(field.name)))
      }
    }

    @Test(arguments: ["limit", "imageLimit"], FieldExit.allCases)
    func aLimitTypedAfterAnAbandonedCompositionIsSavedOrCancelledAsUsual(name: String, exit: FieldExit) async throws {
      try await onSettings { screen in
        try screen.fillHistory()
        let before = try screen.historyIDs()
        let initial = Screen.initialLimit(name)
        try await screen.compose(name == "limit" ? "5" : "10", into: name)
        screen.window.resignKey()
        try await wait()
        screen.window.becomeKey()
        try await wait()
        _ = try await screen.retype("345", into: name)
        switch exit {
        case .return: try await screen.press(.return)
        case .tab: try await screen.press(.tab)
        case .close: screen.window.close()
        case .escape: try await screen.press(.escape)
        }
        try await wait()
        #expect(screen.limit(name) == (exit == .escape ? initial : 345))
        if exit == .escape { #expect(try screen.text(of: name) == String(initial)) }
        #expect(try screen.historyIDs() == before)
      }
    }

    // MARK: - Esc

    @Test(arguments: ["login", "theme:simple", "brightness", "universal", "remove#0", "add", "import", "restore", "showFiles", "none"])
    func escapeClosesTheWindow(name: String) async throws {
      try await onSettings { screen in
        if name == "none" { screen.window.makeFirstResponder(nil) } else { try screen.focus(name) }
        try await wait()
        #expect(!screen.window.keyNavigation.handle(try screen.event(.escape)))
        try await screen.press(.escape)
        #expect(screen.closed == 1)
      }
    }

    @Test func escapeInANumberFieldFirstRevertsAndThenCloses() async throws {
      try await onSettings { screen in
        let field = try #require(try screen.part("limit") as? NSTextField)
        _ = try await screen.retype("345", into: "limit")
        try await screen.press(.escape)
        #expect(screen.closed == 0)
        #expect(screen.focused == "none")
        #expect(field.stringValue == "200")
        try await screen.press(.escape)
        #expect(screen.closed == 1)
        #expect(screen.settings.rules.limit == 200)
      }
    }

    @Test func escapeInTheShortcutFieldFirstLeavesTheField() async throws {
      try await onSettings { screen in
        try screen.focus("shortcut")
        try await wait()
        try await screen.press(.escape)
        #expect(screen.closed == 0)
        #expect(screen.focused == "none")
      }
    }

    // MARK: - スクロール

    @Test func theViewScrollsToThePartWithAMarginInBothDirections() async throws {
      try await onSettings { screen in
        try screen.focus("shortcut")
        let recorder = try screen.part("shortcut")
        recorder.scrollToVisible(recorder.bounds.insetBy(dx: 0, dy: -20))
        try await wait()
        var scrolls = 0
        let forward = Array(Self.allParts.dropFirst()) + ["shortcut"]
        let backward = Self.allParts.reversed() + []
        for (flags, names) in [(NSEvent.ModifierFlags(), forward), (.shift, backward)] {
          for name in names {
            if try await screen.moveAndExpectVisible(to: name, flags) { scrolls += 1 }
          }
        }
        #expect(scrolls >= 4)
      }
    }

    @Test func everyRemoveButtonOfALongListCanBeReachedAndSeen() async throws {
      let apps = (0..<30).map { String(format: "com.example.app%02d", $0) }
      try await onSettings(apps: apps) { screen in
        try screen.focus("universal")
        let removes = apps.indices.map { "remove#\($0)" }
        for name in removes + ["add"] { _ = try await screen.moveAndExpectVisible(to: name, []) }
        for name in removes.reversed() + ["universal"] { _ = try await screen.moveAndExpectVisible(to: name, .shift) }
      }
    }

    // MARK: - マウスと読み上げ

    @Test func clickingEachButtonRunsItsActionOnce() async throws {
      try await onSettings { screen in
        for name in ["import", "showFiles", "remove#1"] {
          try #require(try screen.part(name) as? NSButton, "\(name)").performClick(nil)
          try await wait()
        }
        #expect(screen.calls == Calls(imports: 1, shows: 1))
        #expect(screen.settings.rules.ignoredApps == ["com.example.a"])
      }
    }

    @Test func menusAndRemoveButtonsHaveSpokenNames() async throws {
      try await onSettings { screen in
        for (name, label) in [("brightness", "settings.brightness"), ("restore", "settings.restore")] {
          #expect(spokenName(try screen.part(name)) == L10n.text(label), "\(name)")
        }
        for (row, app) in ["com.example.a", "com.example.b"].enumerated() {
          let spoken = spokenName(try screen.part("remove#\(row)"))
          #expect(spoken.contains(app), "\(spoken)")
        }
      }
    }

    // MARK: - 補助関数

    static let backups = ["2026-01-02", "2026-03-04"].map { URL(filePath: "/nonexistent/copemane-\($0).json") }

    private func onSettings(
      apps: [String] = ["com.example.a", "com.example.b"], backups: [URL] = backups, theme: Theme = .simple, prepared: Bool = true,
      _ body: (Screen) async throws -> Void
    ) async throws {
      let screen = try Screen(apps: apps, backups: backups, theme: theme, prepared: prepared)
      try await wait()
      do {
        try await body(screen)
      } catch {
        try await screen.dismiss()
        throw error
      }
      try await screen.dismiss()
    }

    /// 実物のメニューは、開くと閉じるまで返らない
    private func onPopUp(_ body: (Screen, CountingPopUp) async throws -> Void) async throws {
      try await onSettings(prepared: false) { screen in
        let popUp = CountingPopUp(frame: NSRect(x: 20, y: 20, width: 120, height: 24), pullsDown: false)
        popUp.addItem(withTitle: "項目")
        screen.window.contentViewController = nil
        screen.window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        screen.window.contentView?.addSubview(popUp)
        try #require(screen.window.makeFirstResponder(popUp))
        try await wait()
        try await body(screen, popUp)
      }
    }

    private func choose(_ title: String, in menu: NSPopUpButton) throws {
      let index = menu.indexOfItem(withTitle: title)
      try #require(index >= 0, "\(title) の項目が無い")
      if !menu.pullsDown { menu.selectItem(at: index) }
      try #require(menu.menu).performActionForItem(at: index)
    }

    private func spokenName(_ view: NSView) -> String {
      let elements = NSAccessibility.unignoredChildren(from: [view]).compactMap { $0 as? any NSAccessibilityProtocol }
      return elements.compactMap { $0.accessibilityLabel() ?? $0.accessibilityTitle() }.joined(separator: " ")
    }
  }
}

// MARK: - キー

enum SettingsKey {
  case tab, space, `return`, escape, up, down, left, right

  var code: UInt16 {
    switch self {
    case .tab: 48
    case .space: 49
    case .return: 36
    case .escape: 53
    case .left: 123
    case .right: 124
    case .down: 125
    case .up: 126
    }
  }

  func characters(_ flags: NSEvent.ModifierFlags) -> String {
    switch self {
    case .tab: flags.contains(.shift) ? "\u{19}" : "\t"
    case .space: " "
    case .return: "\r"
    case .escape: "\u{1B}"
    case .up: "\u{F700}"
    case .down: "\u{F701}"
    case .left: "\u{F702}"
    case .right: "\u{F703}"
    }
  }

  var ownFlags: NSEvent.ModifierFlags {
    switch self {
    case .up, .down, .left, .right: [.function, .numericPad]
    default: []
    }
  }
}

/// 上限の欄に数を打った後の、確定か取り消しの操作
enum FieldExit: CaseIterable { case `return`, tab, close, escape }

struct Calls: Equatable, Sendable {
  var imports = 0
  var shows = 0
  var sponsors = 0
  var restored: [URL] = []
}

/// 画面に出さない設定のウインドウ
@MainActor
private final class Screen {
  let defaults = MemoryDefaults()
  let store: Store
  let settings: AppSettings
  let controller: SettingsWindowController
  let window: EscapableWindow
  private(set) var calls = Calls()
  private(set) var closed = 0
  private var observer: (any NSObjectProtocol)?

  init(apps: [String], backups: [URL], theme: Copemane.WindowStyle.Theme, prepared: Bool) throws {
    store = try Store.inMemory()
    defaults.set(theme.rawValue, forKey: "windowTheme")
    settings = AppSettings(defaults: defaults, recorder: HistoryRecorder(store: store))
    settings.rules.ignoredApps = Set(apps)
    let record = Record()
    let actions = SettingsActions(
      importFromMaccy: { record.calls.imports += 1 }, backups: { backups },
      restore: { record.calls.restored.append($0) }, showFiles: { record.calls.shows += 1 },
      openSponsorPage: { record.calls.sponsors += 1 })
    controller = SettingsWindowController(settings: settings, actions: actions)
    window = try #require(controller.window as? EscapableWindow)
    if prepared {
      controller.open { _ in }
    } else {
      window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, actions: actions))
    }
    record.changed = { [unowned self] in calls = $0 }
    observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { [weak self] _ in
      MainActor.assumeIsolated { self?.closed += 1 }
    }
  }

  private final class Record {
    var changed: (Calls) -> Void = { _ in }
    var calls = Calls() { didSet { changed(calls) } }
  }

  /// 記録の終了
  ///
  /// 記録中の欄は、ほかのテストのキーを奪う。
  func dismiss() async throws {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    window.makeFirstResponder(nil)
    try await wait()
    window.close()
    try await wait()
  }

  // MARK: 部品

  private var views: [NSView] {
    func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    return window.contentView.map(descendants) ?? []
  }

  /// 上にあるものから順
  private func topDown(_ views: [NSView]) -> [NSView] {
    views.sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
  }

  private func name(of view: NSView) -> String {
    func row(in same: [NSView]) -> Int { topDown(same).firstIndex(of: view) ?? -1 }
    switch view {
    case is KeyboardShortcuts.RecorderCocoa:
      return "shortcut"
    case is NSSwitch:
      let index = row(in: views.filter { $0 is NSSwitch })
      return index == 0 ? "login" : index == 1 ? "universal" : "switch#\(index)"
    case let theme as ThemeButton:
      return "theme:\(theme.theme.rawValue)"
    case let menu as NSPopUpButton:
      return menu.pullsDown ? "restore" : "brightness"
    case let field as NSTextField where field.isEditable:
      let index = row(in: views.filter { ($0 as? NSTextField)?.isEditable == true && !($0 is NSSearchField) })
      return index == 0 ? "limit" : index == 1 ? "imageLimit" : "field#\(index)"
    case let button as NSButton where button.title == L10n.text("settings.ignored.remove"):
      return "remove#\(row(in: views.filter { ($0 as? NSButton)?.title == button.title }))"
    case let button as NSButton:
      for (key, name) in [("settings.ignored.add", "add"), ("settings.import", "import"), ("settings.showFiles", "showFiles"), ("sponsor.open", "sponsor")]
      where button.title == L10n.text(key) { return name }
      return "\(type(of: view))"
    default:
      return "\(type(of: view))"
    }
  }

  private var focusedView: NSView? {
    if let editor = window.firstResponder as? NSTextView, let owner = editor.delegate as? NSView { return owner }
    return window.firstResponder as? NSView
  }

  var focused: String { focusedView.map(name) ?? "none" }

  func part(_ name: String) throws -> NSView {
    try #require(views.first { self.name(of: $0) == name }, "\(name) の AppKit の部品が画面に無い")
  }

  func focus(_ name: String) throws {
    try #require(window.makeFirstResponder(try part(name)), "\(name) にフォーカスを置けない")
  }

  /// 入力欄の打ち直し
  func retype(_ text: String, into name: String) async throws -> NSTextView {
    try focus(name)
    let editor = try #require((try part(name) as? NSTextField)?.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    editor.insertText(text, replacementRange: editor.selectedRange())
    try await wait()
    return editor
  }

  // MARK: 上限と履歴

  static func initialLimit(_ name: String) -> Int { name == "limit" ? 200 : 500 }

  func limit(_ name: String) -> Int { name == "limit" ? settings.rules.limit : settings.imageMegabytes }

  func text(of name: String) throws -> String { try #require(try part(name) as? NSTextField).stringValue }

  /// 架空の履歴
  ///
  /// 画像は合計 18 MB で、画像の上限を下限の 10 MB まで下げると消える画像が出る。
  func fillHistory() throws {
    for i in 0..<20 { try store.addItem(name: "", body: "架空の文字 \(i)", to: ItemGroup.unregisteredID, now: .now + Double(i)) }
    for i in 0..<3 {
      let image = ImageContent(png: Data(repeating: UInt8(i), count: 6_000_000), thumbnail: Data(), width: 10 + i, height: 10)
      try store.addImage(image, name: "", to: ItemGroup.unregisteredID, now: .now + Double(100 + i))
    }
  }

  func historyIDs() throws -> [Int64] { try store.rows(in: .history, query: "").map(\.id) }

  /// 日本語入力の変換中にする打ち直し
  func compose(_ text: String, into name: String) async throws {
    try focus(name)
    let editor = try #require((try part(name) as? NSTextField)?.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    editor.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: editor.selectedRange())
    try await wait()
    try #require(editor.hasMarkedText(), "変換中にならない")
  }

  // MARK: キー

  func event(_ key: SettingsKey, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false, window other: NSWindow? = nil) throws -> NSEvent {
    let all = flags.union(key.ownFlags)
    return try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: all, timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: (other ?? window).windowNumber, context: nil, characters: key.characters(all),
      charactersIgnoringModifiers: key.characters(all), isARepeat: repeating, keyCode: key.code))
  }

  /// キーの送信
  ///
  /// AppKit は、画面に出ていないウインドウへキーを届けない。
  func press(_ key: SettingsKey, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false) async throws {
    let target = focusedView
    let isText = window.firstResponder is NSTextView
    // Mac の画面や登録を変えないため
    if [.space, .return, .up, .down].contains(key), let target {
      try #require(!(target is NSPopUpButton) || target is CountingPopUp, "実物のメニューへは送れない")
      try #require(!(target is KeyboardShortcuts.RecorderCocoa), "ショートカットの欄へは送れない")
      if key == .space || key == .return { try #require(!["login", "add"].contains(name(of: target)), "\(name(of: target)) は押せない") }
    }
    let event = try event(key, flags, repeating: repeating)
    if sendThroughApp(event), !(target is KeyboardShortcuts.RecorderCocoa) {
      if key == .escape, !isText {
        window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      } else if target != nil {
        window.sendEvent(event)
      }
    }
    try await wait()
  }

  /// スクロールしたら true
  func moveAndExpectVisible(to name: String, _ flags: NSEvent.ModifierFlags) async throws -> Bool {
    let next = try part(name)
    let scroll = try #require(next.enclosingScrollView)
    let document = try #require(scroll.documentView)
    let before = scroll.documentVisibleRect
    try await press(.tab, flags)
    try #require(focused == name, "Tab で \(name) に移らない")
    let part = try #require(focusedView)
    let wanted = part.convert(part.bounds, to: document).insetBy(dx: 0, dy: -20).intersection(document.bounds)
    let after = scroll.documentVisibleRect
    #expect(wanted.minY >= after.minY - 0.5 && wanted.maxY <= after.maxY + 0.5, "\(name) が余白ごと見えない: \(wanted) \(after)")
    // 隠れていた側の余白は、ちょうど 20pt
    if wanted.maxY > before.maxY + 0.5 { #expect(abs(after.maxY - wanted.maxY) < 1, "\(name) の先の余白: \(wanted) \(after)") }
    if wanted.minY < before.minY - 0.5 { #expect(abs(after.minY - wanted.minY) < 1, "\(name) の手前の余白: \(wanted) \(after)") }
    return abs(after.minY - before.minY) > 0.5
  }
}

/// メニューを画面に出さず、開く指示だけを数える
private final class CountingPopUp: NSPopUpButton {
  var opens = 0
  override func performClick(_ sender: Any?) { opens += 1 }
  override func keyDown(with event: NSEvent) {}
}

/// - Returns: アプリが消費せず、AppKit の処理まで渡ったら true
@MainActor
private func sendThroughApp(_ event: NSEvent) -> Bool {
  final class Seen { var value = false }
  let seen = Seen()
  let number = event.windowNumber, code = event.keyCode
  let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
    if $0.windowNumber == number, $0.keyCode == code { seen.value = true }
    return $0
  }
  NSApp.sendEvent(event)
  if let monitor { NSEvent.removeMonitor(monitor) }
  return seen.value
}

@MainActor
private func wait() async throws {
  try await Task.sleep(for: .milliseconds(20))
}
