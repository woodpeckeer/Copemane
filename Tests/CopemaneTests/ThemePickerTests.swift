import AppKit
@testable import CopemaneCore
import SwiftUI
import Testing
@testable import Copemane

extension AppEventTests {
  @MainActor
  @Suite(.serialized) struct ThemePickerTests {
    typealias Theme = Copemane.WindowStyle.Theme
    typealias Brightness = Copemane.WindowStyle.Brightness

    enum Arrow: CaseIterable {
      case left, up, right, down
      var code: UInt16 {
        switch self {
        case .left: 123
        case .right: 124
        case .down: 125
        case .up: 126
        }
      }
      var character: String {
        switch self {
        case .up: "\u{F700}"
        case .down: "\u{F701}"
        case .left: "\u{F702}"
        case .right: "\u{F703}"
        }
      }
      var isForward: Bool { self == .right || self == .down }
    }

    let defaults = MemoryDefaults()
    let store: Store

    init() throws {
      _ = NSApplication.shared
      store = try Store.inMemory()
    }

    private func settings(_ theme: Theme = .simple, _ brightness: Brightness = .system) -> AppSettings {
      defaults.set(theme.rawValue, forKey: "windowTheme")
      defaults.set(brightness.rawValue, forKey: "windowBrightness")
      return AppSettings(defaults: defaults, recorder: HistoryRecorder(store: store))
    }

    // MARK: - 設定の画面

    private func settingsWindow(_ settings: AppSettings, style: NSWindow.StyleMask = [.titled, .closable]) -> NSWindow {
      let actions = SettingsActions(importFromMaccy: {}, backups: { [] }, restore: { _ in }, showFiles: {})
      let window = EscapableWindow(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, actions: actions))
      wait()
      return window
    }

    private func wait() { RunLoop.main.run(until: .now + 0.02) }

    private func descendants(of view: NSView) -> [NSView] {
      view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func picker(in window: NSWindow) throws -> ThemeButtons {
      let content = try #require(window.contentView)
      let found = descendants(of: content).compactMap { $0 as? ThemeButtons }
      try #require(found.count == 1)
      try #require(found[0].buttons.map(\.theme) == Theme.allCases)
      return found[0]
    }

    private func selected(_ picker: ThemeButtons) -> [Theme] {
      picker.buttons.filter { $0.state == .on }.map(\.theme)
    }

    private func keyDownEvent(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
      try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    @Test func lineUpEveryThemeInOrderAtTheDesignedSize() throws {
      let window = settingsWindow(settings())
      let picker = try picker(in: window)
      #expect(picker.frame.size == NSSize(width: 178, height: 76))
      #expect(picker.buttons.map(\.frame.size) == [NSSize(width: 84, height: 76), NSSize(width: 84, height: 76)])
      #expect(picker.buttons[1].frame.minX - picker.buttons[0].frame.maxX == 10)
      #expect(picker.buttons.map(\.title) == Theme.allCases.map { L10n.text("settings.theme.\($0.rawValue)") })
      #expect(picker.buttons.allSatisfy { !$0.isHiddenOrHasHiddenAncestor })
    }

    @Test(arguments: Theme.allCases)
    func showsTheSavedThemeAsTheOnlySelection(theme: Theme) throws {
      let settings = settings(theme)
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      #expect(selected(picker) == [theme])
      for next in Theme.allCases.reversed() + Theme.allCases {
        settings.style.theme = next
        wait()
        #expect(selected(picker) == [next])
      }
    }

    @Test(arguments: [(Theme.simple, Theme.drawer), (.drawer, .simple)])
    func pressingAThemeSavesItAndNotifiesOnce(from: Theme, to: Theme) throws {
      let settings = settings(from)
      var told: [Copemane.WindowStyle] = []
      settings.onStyleChange = { told.append($0) }
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      #expect(told.isEmpty)

      try #require(picker.buttons.first { $0.theme == to }).performClick(nil)
      wait()

      #expect(settings.style.theme == to)
      #expect(defaults.object(forKey: "windowTheme") as? String == to.rawValue)
      #expect(told == [Copemane.WindowStyle(theme: to)])
      #expect(selected(picker) == [to])
    }

    @Test(arguments: Theme.allCases)
    func pressingTheSelectedThemeChangesNothing(theme: Theme) throws {
      let settings = settings(theme)
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings)
      let picker = try picker(in: window)

      try #require(picker.buttons.first { $0.theme == theme }).performClick(nil)
      wait()

      #expect(settings.style.theme == theme)
      #expect(told == 0)
      #expect(selected(picker) == [theme])
    }

    // MARK: - クリック

    /// 画面の外に置ける、枠なしウインドウの表示
    private func showOffScreen(_ window: NSWindow) throws {
      window.alphaValue = 0
      window.setFrameOrigin(NSPoint(x: -3000, y: -3000))
      window.orderFrontRegardless()
      try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(window.frame) })
    }

    /// release は、押したまま動かして離す位置
    private func click(_ point: NSPoint, of view: NSView, in window: NSWindow, release: NSPoint? = nil) {
      let start = view.convert(point, to: nil), end = view.convert(release ?? point, to: nil), number = window.windowNumber
      var steps: [(NSEvent.EventType, NSPoint)] = [(.leftMouseDown, start)]
      if release != nil { steps.append((.leftMouseDragged, end)) }
      steps.append((.leftMouseUp, end))
      func processEvents(within seconds: TimeInterval) {
        while let next = NSApp.nextEvent(matching: .any, until: .now + seconds, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
      }
      processEvents(within: 0.01)
      // 外から積むと残りが実行されず成功になるための、内側の投入
      RunLoop.main.perform { [steps] in
        MainActor.assumeIsolated {
          for (type, location) in steps {
            guard let event = NSEvent.mouseEvent(
              with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            else { return }
            NSApp.postEvent(event, atStart: false)
          }
        }
      }
      processEvents(within: 0.05)
      wait()
    }

    private func other(than theme: Theme) -> Theme { theme == .simple ? .drawer : .simple }

    @Test(arguments: Theme.allCases)
    func pressingAnywhereOnAButtonSelectsIt(theme: Theme) throws {
      let settings = settings(other(than: theme))
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings, style: .borderless)
      let picker = try picker(in: window)
      let button = try #require(picker.buttons.first { $0.theme == theme })
      defer { window.close() }
      try showOffScreen(window)

      let places = [
        ("縮図の中央", NSPoint(x: 42, y: 29)), ("左上の端", NSPoint(x: 1, y: 1)), ("右上の端", NSPoint(x: 83, y: 1)),
        ("左下の端", NSPoint(x: 1, y: 75)), ("右下の端", NSPoint(x: 83, y: 75)), ("輪の余白", NSPoint(x: 2, y: 29)),
        ("名前", NSPoint(x: 42, y: 68)),
      ]
      for (name, point) in places {
        settings.style.theme = other(than: theme)
        wait()
        told = 0
        click(point, of: button, in: window)
        #expect(settings.style.theme == theme, "\(name)")
        #expect(told == 1, "\(name)")
        #expect(selected(picker) == [theme], "\(name)")
      }
    }

    @Test(arguments: Theme.allCases)
    func pressingBetweenTheButtonsChangesNothing(theme: Theme) throws {
      let settings = settings(theme)
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings, style: .borderless)
      let picker = try picker(in: window)
      defer { window.close() }
      try showOffScreen(window)

      for y in [29.0, 68] {
        click(NSPoint(x: 89, y: y), of: picker.buttons[0], in: window)
      }
      #expect(settings.style.theme == theme)
      #expect(told == 0)
      #expect(selected(picker) == [theme])

      // クリックが届くことの確認
      let next = try #require(picker.buttons.first { $0.theme != theme })
      click(NSPoint(x: 42, y: 29), of: next, in: window)
      #expect(settings.style.theme == next.theme)
      #expect(told == 1)
    }

    @Test(arguments: Theme.allCases)
    func releasingOutsideTheButtonSelectsNothing(theme: Theme) throws {
      let settings = settings(other(than: theme))
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings, style: .borderless)
      let picker = try picker(in: window)
      let button = try #require(picker.buttons.first { $0.theme == theme })
      defer { window.close() }
      try showOffScreen(window)

      let center = NSPoint(x: 42, y: 29)
      for outside in [NSPoint(x: 42, y: -20), NSPoint(x: 42, y: 100)] {
        click(center, of: button, in: window, release: outside)
        #expect(settings.style.theme == other(than: theme))
        #expect(told == 0)
        #expect(selected(picker) == [other(than: theme)])
        #expect(!button.isHighlighted)
      }

      // クリックが届くことの確認
      click(center, of: button, in: window)
      #expect(settings.style.theme == theme)
      #expect(told == 1)
    }

    // MARK: - キー操作

    @Test(arguments: Arrow.allCases)
    func arrowsSelectTheNeighbourAndMoveTheFocus(arrow: Arrow) throws {
      let from: Theme = arrow.isForward ? .simple : .drawer
      let to: Theme = arrow.isForward ? .drawer : .simple
      let settings = settings(from)
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      let start = try #require(picker.buttons.first { $0.theme == from })
      let next = try #require(picker.buttons.first { $0.theme == to })
      try #require(window.makeFirstResponder(start))

      start.keyDown(with: try keyDownEvent(arrow.character, arrow.code, [.numericPad, .function], in: window))
      wait()

      #expect(settings.style.theme == to)
      #expect(told == 1)
      #expect(selected(picker) == [to])
      #expect(window.firstResponder === next)
    }

    @Test(arguments: Arrow.allCases)
    func arrowsStopAtTheEnds(arrow: Arrow) throws {
      let end: Theme = arrow.isForward ? .drawer : .simple
      let settings = settings(end)
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      let button = try #require(picker.buttons.first { $0.theme == end })
      try #require(window.makeFirstResponder(button))
      // 上下どちらへも動ける、途中のスクロール位置
      let scroll = try #require(button.enclosingScrollView)
      scroll.contentView.scroll(to: NSPoint(x: 0, y: scroll.contentView.bounds.minY + 60))
      scroll.reflectScrolledClipView(scroll.contentView)
      wait()
      let position = scroll.contentView.bounds.origin

      button.keyDown(with: try keyDownEvent(arrow.character, arrow.code, [.numericPad, .function], in: window))
      wait()

      #expect(settings.style.theme == end)
      #expect(told == 0)
      #expect(selected(picker) == [end])
      #expect(window.firstResponder === button)
      #expect(scroll.contentView.bounds.origin == position)

      // 端の矢印の受け渡し
      let above = button.nextResponder
      let recorder = KeyRecorder()
      button.nextResponder = recorder
      button.keyDown(with: try keyDownEvent(arrow.character, arrow.code, [.numericPad, .function], in: window))
      button.nextResponder = above
      #expect(recorder.codes.isEmpty)
    }

    private final class KeyRecorder: NSResponder {
      var codes: [UInt16] = []
      override func keyDown(with event: NSEvent) { codes.append(event.keyCode) }
    }

    @Test(arguments: Arrow.allCases, [NSEvent.ModifierFlags.command, .option, .shift, .control])
    func arrowsWithAModifierArePassedOn(arrow: Arrow, modifier: NSEvent.ModifierFlags) throws {
      let from: Theme = arrow.isForward ? .simple : .drawer
      let settings = settings(from)
      var told = 0
      settings.onStyleChange = { _ in told += 1 }
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      let button = try #require(picker.buttons.first { $0.theme == from })
      try #require(window.makeFirstResponder(button))

      let above = button.nextResponder
      let recorder = KeyRecorder()
      button.nextResponder = recorder
      button.keyDown(with: try keyDownEvent(arrow.character, arrow.code, [modifier, .numericPad, .function], in: window))
      button.nextResponder = above
      wait()

      #expect(recorder.codes == [arrow.code])
      #expect(settings.style.theme == from)
      #expect(told == 0)
      #expect(selected(picker) == [from])
      #expect(window.firstResponder === button)
    }

    @Test(arguments: Theme.allCases)
    func escapeOnAThemeButtonStillClosesTheWindow(theme: Theme) throws {
      let window = settingsWindow(settings())
      let button = try #require(try picker(in: window).buttons.first { $0.theme == theme })
      try #require(window.makeFirstResponder(button))
      var closed = 0
      let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in
        MainActor.assumeIsolated { closed += 1 }
      }
      defer { NotificationCenter.default.removeObserver(observer) }

      // 親へ渡る Esc
      let above = button.nextResponder
      let recorder = KeyRecorder()
      button.nextResponder = recorder
      button.keyDown(with: try keyDownEvent("\u{1B}", 53, in: window))
      button.nextResponder = above
      #expect(recorder.codes == [53])

      // フォーカス位置からの取り消し
      window.firstResponder?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      wait()
      #expect(closed == 1)
    }

    // MARK: - ほかの項目

    @Test func pickingAThemeKeepsTheNumberBeingTyped() throws {
      let settings = settings()
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      let content = try #require(window.contentView)
      let field = try #require(descendants(of: content).lazy.compactMap { $0 as? NSTextField }.first { $0.isEditable && $0.stringValue == "200" })
      window.makeFirstResponder(field)
      let editor = try #require(field.currentEditor() as? NSTextView)
      editor.selectAll(nil)
      editor.insertText("345", replacementRange: editor.selectedRange())
      wait()

      try #require(picker.buttons.last).performClick(nil)
      wait()

      #expect(settings.style.theme == .drawer)
      #expect(editor.string == "345")
      #expect(field.stringValue == "345")
    }

    // MARK: - 読み上げ

    /// 読み上げ機能に届く要素
    private func spoken(_ elements: [Any]) -> [any NSAccessibilityProtocol] {
      NSAccessibility.unignoredChildren(from: elements).compactMap { $0 as? any NSAccessibilityProtocol }
    }

    @Test(arguments: Theme.allCases)
    func isSpokenAsANamedRadioGroup(theme: Theme) throws {
      let settings = settings(theme)
      let window = settingsWindow(settings)
      let picker = try picker(in: window)

      let groups = spoken([picker])
      try #require(groups.count == 1)
      #expect(groups[0].accessibilityRole() == .radioGroup)
      #expect(groups[0].accessibilityLabel() == L10n.text("settings.theme"))

      for current in [theme] + Theme.allCases {
        settings.style.theme = current
        wait()
        let radios = spoken(groups[0].accessibilityChildren() ?? [])
        try #require(radios.count == Theme.allCases.count)
        #expect(radios.allSatisfy { $0.accessibilityRole() == .radioButton })
        #expect(radios.map { $0.accessibilityTitle() ?? $0.accessibilityLabel() } == Theme.allCases.map { L10n.text("settings.theme.\($0.rawValue)") })
        #expect(radios.map { ($0.accessibilityValue() as? NSNumber)?.intValue } == Theme.allCases.map { $0 == current ? 1 : 0 })
      }
    }

    // MARK: - 描画の補助関数

    private func canvas(_ width: Int, _ height: Int) throws -> NSBitmapImageRep {
      try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
    }

    private func draw(width: Int, height: Int, under appearance: NSAppearance, _ body: () -> Void) throws -> NSBitmapImageRep {
      let bitmap = try canvas(width, height)
      let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = context
      appearance.performAsCurrentDrawingAppearance(body)
      return bitmap
    }

    /// colors は、下から順に重ねる色
    private func swatch(_ colors: [NSColor], under appearance: NSAppearance) throws -> NSColor {
      let bitmap = try draw(width: 4, height: 4, under: appearance) {
        for color in colors {
          color.setFill()
          NSBezierPath(rect: NSRect(x: 0, y: 0, width: 4, height: 4)).fill()
        }
      }
      return try #require(bitmap.colorAt(x: 1, y: 1))
    }

    private func parts(_ color: NSColor) -> [CGFloat] { [color.redComponent, color.greenComponent, color.blueComponent] }

    private func isSame(_ first: NSColor, _ second: NSColor, within tolerance: CGFloat = 0.015) -> Bool {
      abs(first.alphaComponent - second.alphaComponent) < 0.015 && zip(parts(first), parts(second)).allSatisfy { abs($0 - $1) < tolerance }
    }

    private func appearance(dark: Bool) throws -> NSAppearance {
      try #require(NSAppearance(named: dark ? .darkAqua : .aqua))
    }

    /// 色を調べる点と、下から順に重なる色
    private func samplePoints(_ theme: Theme) -> [(name: String, x: Int, y: Int, colors: [NSColor])] {
      let drawer = Palette.drawer
      let gray = NSColor(name: nil) { appearance in
        let value: CGFloat = (appearance.isDark ? 40 : 240) / 255
        return NSColor(srgbRed: value, green: value, blue: value, alpha: 1)
      }
      let isDrawer = theme == .drawer
      let sidebar = isDrawer ? drawer.sidebarBackground : gray
      let selection = isDrawer ? drawer.items.strongBackground : .selectedContentBackgroundColor
      let window = isDrawer ? drawer.windowBackground : .windowBackgroundColor
      let content = isDrawer ? drawer.contentBackground : .controlBackgroundColor
      return [
        ("地", 40, 47, [window]),
        ("左の一覧", 10, 37, [sidebar]),
        ("一覧", 39, 33, [content]),
        ("選択行", 72, 23, [selection]),
        ("検索欄", 30, 5, [isDrawer ? drawer.fieldBackground : .textBackgroundColor]),
        ("左の一覧の文字", 9, 24, [sidebar, isDrawer ? drawer.sidebar.text : .secondaryLabelColor]),
        ("選択行の文字", 30, 23, [selection, isDrawer ? drawer.items.strongText : .alternateSelectedControlTextColor]),
        ("左の一覧の選択", 15, 15, [sidebar, isDrawer ? drawer.sidebar.weakBackground : .unemphasizedSelectedContentBackgroundColor]),
        ("左の一覧の選択の文字", 8, 17, [sidebar, isDrawer ? drawer.sidebar.weakBackground : .unemphasizedSelectedContentBackgroundColor, isDrawer ? drawer.sidebar.weakText : .secondaryLabelColor]),
        ("項目の文字", 30, 16, [content, isDrawer ? drawer.items.text : .labelColor]),
        ("説明の文字", 55, 16, [content, isDrawer ? drawer.items.secondaryText : .secondaryLabelColor]),
        ("並び順の枠", 67, 5, [window, isDrawer ? drawer.fieldBorder : .separatorColor]),
      ]
    }

    /// offset は、絵の中の縮図の左上
    private func expectSample(_ bitmap: NSBitmapImageRep, _ theme: Theme, dark: Bool, offset: Int = 0) throws {
      let expected = try appearance(dark: dark)
      for point in samplePoints(theme) {
        let actual = try #require(bitmap.colorAt(x: point.x + offset, y: point.y + offset))
        #expect(isSame(actual, try swatch(point.colors, under: expected)), "\(point.name) \(theme) dark=\(dark)")
      }
    }

    // MARK: - 縮図

    @Test(arguments: Theme.allCases, [false, true])
    func sampleUsesTheColorsOfTheWindow(theme: Theme, dark: Bool) throws {
      let image = WindowSample.image(Copemane.WindowStyle(theme: theme).palette, try appearance(dark: dark))
      #expect(image.size == NSSize(width: 76, height: 50))
      // 指定と逆の明るさの画面への描画
      let bitmap = try draw(width: 76, height: 50, under: try appearance(dark: !dark)) {
        image.draw(in: NSRect(origin: .zero, size: WindowSample.size))
      }
      try expectSample(bitmap, theme, dark: dark)
    }

    @Test(arguments: Theme.allCases)
    func sampleWithoutABrightnessFollowsTheScreen(theme: Theme) throws {
      let image = WindowSample.image(Copemane.WindowStyle(theme: theme).palette, nil)
      for dark in [false, true, false] {
        let bitmap = try draw(width: 76, height: 50, under: try appearance(dark: dark)) {
          image.draw(in: NSRect(origin: .zero, size: WindowSample.size))
        }
        try expectSample(bitmap, theme, dark: dark)
      }
    }

    // MARK: - ボタンの見た目

    /// 輪の四辺それぞれの、中央の点
    private let ringPoints = [(42, 1), (1, 29), (82, 29), (42, 56)]

    private func button(_ theme: Theme, dark: Bool) throws -> ThemeButton {
      let button = ThemeButton(theme: theme)
      button.frame = NSRect(x: 0, y: 0, width: 84, height: 76)
      button.appearance = try appearance(dark: dark)
      button.sampleAppearance = button.appearance
      return button
    }

    /// 画面の外に等倍で描いた絵
    private func render(_ view: NSView) throws -> NSBitmapImageRep {
      let bitmap = try canvas(Int(view.bounds.width), Int(view.bounds.height))
      view.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: bitmap) }
      return bitmap
    }

    private func colors(_ bitmap: NSBitmapImageRep, at points: [(Int, Int)]) throws -> [NSColor] {
      try points.map { try #require(bitmap.colorAt(x: $0.0, y: $0.1)) }
    }

    private func pointerEvent(_ type: NSEvent.EventType) throws -> NSEvent {
      try #require(NSEvent.enterExitEvent(
        with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    @Test(arguments: Theme.allCases, [false, true])
    func drawsItsSampleInsideTheRing(theme: Theme, dark: Bool) throws {
      let button = try button(theme, dark: dark)
      let bitmap = try render(button)
      try expectSample(bitmap, theme, dark: dark, offset: 4)
      // 縮図の外の余白
      for color in try colors(bitmap, at: [(3, 29), (80, 29), (42, 3), (42, 54), (42, 59)]) {
        #expect(color.alphaComponent < 0.01)
      }
    }

    @Test(arguments: Theme.allCases, [false, true])
    func theRingShowsSelectionAndPointer(theme: Theme, dark: Bool) throws {
      let button = try button(theme, dark: dark)
      let accent = try swatch([.controlAccentColor], under: try appearance(dark: dark))
      let faint = try swatch([.quaternaryLabelColor], under: try appearance(dark: dark))
      func expectRing(_ expected: NSColor?, _ label: Comment) throws {
        for color in try colors(try render(button), at: ringPoints) {
          if let expected {
            // 薄い色で広げる、色の許容差
            #expect(isSame(color, expected, within: expected.alphaComponent < 0.5 ? 0.1 : 0.015), label)
          } else {
            #expect(color.alphaComponent < 0.01, label)
          }
        }
      }

      try expectRing(nil, "未選択")
      button.mouseEntered(with: try pointerEvent(.mouseEntered))
      #expect(button.isHovered)
      try expectRing(faint, "ポインタ")
      button.state = .on
      try expectRing(accent, "選択中とポインタ")
      button.mouseExited(with: try pointerEvent(.mouseExited))
      #expect(!button.isHovered)
      try expectRing(accent, "選択中")
      // 輪の太さ
      let edge = try colors(try render(button), at: [(42, 0), (42, 2), (42, 3)])
      #expect(isSame(edge[0], accent))
      #expect(isSame(edge[1], accent))
      #expect(edge[2].alphaComponent < 0.01)
      button.state = .off
      try expectRing(nil, "選択を外した後")
    }

    @Test func tracksThePointer() throws {
      let window = settingsWindow(settings())
      for button in try picker(in: window).buttons {
        button.updateTrackingAreas()
        #expect(button.trackingAreas.contains { area in
          area.options.contains(.mouseEnteredAndExited) && (area.options.contains(.inVisibleRect) || area.rect == button.bounds)
        })
      }
    }

    @Test(arguments: Theme.allCases, [false, true])
    func theSampleFadesOnlyWhilePressed(theme: Theme, dark: Bool) throws {
      let button = try button(theme, dark: dark)
      let inside = samplePoints(theme).map { ($0.x + 4, $0.y + 4) }
      let usual = try colors(try render(button), at: inside)
      #expect(usual.allSatisfy { abs($0.alphaComponent - 1) < 0.01 })

      button.isHighlighted = true
      #expect(try colors(try render(button), at: inside).allSatisfy { abs($0.alphaComponent - 0.7) < 0.02 })

      button.isHighlighted = false
      #expect(try colors(try render(button), at: inside) == usual)
    }

    @Test(arguments: Theme.allCases, [NSControl.StateValue.off, .on])
    func writesTheNameBelowTheSample(theme: Theme, state: NSControl.StateValue) throws {
      let button = try button(theme, dark: false)
      button.state = state
      let bitmap = try render(button)
      func isPainted(_ x: Int, _ y: Int) -> Bool { (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 }
      let columns = (0..<84).filter { x in (62..<76).contains { isPainted(x, $0) } }
      #expect((58..<62).allSatisfy { y in (0..<84).allSatisfy { !isPainted($0, y) } })
      let left = try #require(columns.first), right = try #require(columns.last)
      #expect(left > 0 && right < 83)
      #expect(abs(CGFloat(left + right + 1) / 2 - 42) <= 2)
    }

    // MARK: - 名前の色

    @Test(arguments: Theme.allCases, [false, true])
    func writesBothNamesInTheLabelColor(theme: Theme, dark: Bool) throws {
      let button = try button(theme, dark: dark)
      let label = try swatch([.labelColor], under: try appearance(dark: dark))
      for state in [NSControl.StateValue.off, .on] {
        button.state = state
        let bitmap = try render(button)
        // 名前で最も濃い点
        let painted = (62..<76).flatMap { y in (0..<84).compactMap { bitmap.colorAt(x: $0, y: y) } }
        let darkest = try #require(painted.max { $0.alphaComponent < $1.alphaComponent })
        #expect(abs(darkest.alphaComponent - label.alphaComponent) < 0.06, "state=\(state.rawValue)")
        #expect(zip(parts(darkest), parts(label)).allSatisfy { abs($0 - $1) < 0.1 }, "state=\(state.rawValue)")
      }
    }

    // MARK: - 描き直し

    /// 操作の後の描画回数を返す count の受け渡し
    private func countingDraws(_ body: (_ count: (ThemeButton, () throws -> Void) throws -> Int) throws -> Void) throws {
      typealias Draw = @convention(c) (AnyObject, Selector, NSRect) -> Void
      let selector = #selector(NSView.draw(_:))
      let method = try #require(class_getInstanceMethod(ThemeButton.self, selector))
      let original = method_getImplementation(method)
      let call = unsafeBitCast(original, to: Draw.self)
      var draws: [ObjectIdentifier: Int] = [:]
      let block: @convention(block) (AnyObject, NSRect) -> Void = { button, rect in
        draws[ObjectIdentifier(button), default: 0] += 1
        call(button, selector, rect)
      }
      let replacement = imp_implementationWithBlock(block)
      method_setImplementation(method, replacement)
      defer {
        method_setImplementation(method, original)
        imp_removeBlock(replacement)
      }
      try body { button, action in
        @MainActor func display() {
          wait()
          button.window?.displayIfNeeded()
        }
        display()
        draws = [:]
        try action()
        display()
        return draws[ObjectIdentifier(button)] ?? 0
      }
    }

    @Test(arguments: Theme.allCases)
    func redrawsWhenThePointerComesAndGoes(theme: Theme) throws {
      let window = settingsWindow(settings())
      let button = try #require(try picker(in: window).buttons.first { $0.theme == theme })
      try countingDraws { count in
        let entered = try pointerEvent(.mouseEntered), exited = try pointerEvent(.mouseExited)
        let untouched = try count(button) {}
        let came = try count(button) { button.mouseEntered(with: entered) }
        let went = try count(button) { button.mouseExited(with: exited) }
        #expect(untouched == 0)
        #expect(came > 0)
        #expect(went > 0)
      }
    }

    @Test(arguments: Theme.allCases)
    func redrawsWhenTheBrightnessOrTheThemeChanges(theme: Theme) throws {
      let settings = settings(theme)
      let window = settingsWindow(settings)
      let picker = try picker(in: window)
      try countingDraws { count in
        for button in picker.buttons {
          for brightness in [Brightness.dark, .light, .system] {
            let draws = try count(button) { settings.style.brightness = brightness }
            #expect(draws > 0, "\(button.theme) \(brightness)")
          }
          for next in [other(than: theme), theme] {
            let draws = try count(button) { settings.style.theme = next }
            #expect(draws > 0, "\(button.theme) \(next)")
          }
        }
      }
    }

    @Test(arguments: [false, true])
    func redrawsWhenTheAppAppearanceChanges(startsDark: Bool) throws {
      try withAppAppearance(dark: startsDark) {
        let window = settingsWindow(settings())
        let picker = try picker(in: window)
        try countingDraws { count in
          for button in picker.buttons {
            for dark in [!startsDark, startsDark] {
              let next = try appearance(dark: dark)
              let draws = try count(button) { NSApp.appearance = next }
              #expect(draws > 0, "\(button.theme) dark=\(dark)")
            }
          }
        }
      }
    }

    // MARK: - 明るさ

    /// 全ボタンの縮図と、指定の明るさの照合
    private func expectSamples(_ picker: ThemeButtons, dark: Bool) throws {
      for button in picker.buttons {
        try expectSample(try render(button), button.theme, dark: dark, offset: 4)
      }
    }

    private func withAppAppearance(dark: Bool, _ body: () throws -> Void) throws {
      let before = NSApp.appearance
      defer { NSApp.appearance = before }
      NSApp.appearance = try appearance(dark: dark)
      try body()
    }

    @Test(arguments: [false, true])
    func samplesFollowTheBrightnessSetting(screenIsDark: Bool) throws {
      try withAppAppearance(dark: screenIsDark) {
        let settings = settings()
        let window = settingsWindow(settings)
        let picker = try picker(in: window)
        try expectSamples(picker, dark: screenIsDark)
        for (brightness, dark) in [(Brightness.dark, true), (.light, false), (.system, screenIsDark)] {
          settings.style.brightness = brightness
          wait()
          try expectSamples(picker, dark: dark)
        }
      }
    }

    @Test(arguments: [false, true])
    func samplesFollowTheScreenWhileOpen(startsDark: Bool) throws {
      try withAppAppearance(dark: startsDark) {
        let window = settingsWindow(settings())
        let picker = try picker(in: window)
        try expectSamples(picker, dark: startsDark)
        for dark in [!startsDark, startsDark] {
          NSApp.appearance = try appearance(dark: dark)
          wait()
          try expectSamples(picker, dark: dark)
        }
      }
    }

    @Test(arguments: [false, true])
    func onlyTheSamplesTakeTheOppositeBrightness(screenIsDark: Bool) throws {
      try withAppAppearance(dark: screenIsDark) {
        let settings = settings()
        let window = settingsWindow(settings)
        let picker = try picker(in: window)
        settings.style.brightness = screenIsDark ? .light : .dark
        wait()
        try expectSamples(picker, dark: !screenIsDark)
        #expect(window.appearance == nil)
        #expect(window.effectiveAppearance.isDark == screenIsDark)
        #expect(picker.effectiveAppearance.isDark == screenIsDark)
      }
    }
  }
}
