import AppKit
@testable import CopemaneCore
import Testing
@testable import Copemane

@MainActor
@Suite struct SettingsButtonTests {
  enum Pointer: CaseIterable { case away, over, down }
  enum Edit: CaseIterable { case item, emptiedBody, newItem, group }
  enum Situation: CaseIterable { case item, group, history, emptyGroup, noResults, noAccess }

  let store: Store
  let model: MainModel
  let mail: ItemGroup

  init() throws {
    store = try Store.inMemory()
    mail = try store.addGroup(name: "メール", icon: "envelope")
    _ = try store.addItem(name: "名前", body: "中身", to: mail.id)
    _ = try store.addItem(name: "", body: "履歴の文字", to: ItemGroup.unregisteredID)
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .withUniqueName())
  }

  private func panel(_ theme: WindowStyle.Theme = .simple, _ brightness: WindowStyle.Brightness = .light) -> PanelController {
    let panel = PanelController(model: model, defaults: MemoryDefaults(), style: WindowStyle(theme: theme, brightness: brightness))
    model.resetForOpening()
    panel.controller.view.layoutSubtreeIfNeeded()
    return panel
  }

  /// 窓の中で中央を押せるボタン
  private func placedButton(_ panel: PanelController) throws -> SettingsButton {
    let view = panel.controller.view
    view.layoutSubtreeIfNeeded()
    let button = panel.controller.settingsButton
    try #require(button.isDescendant(of: view))
    try #require(hit(view, NSPoint(x: button.bounds.midX, y: button.bounds.midY), of: button)?.isDescendant(of: button) == true)
    return button
  }

  private func hit(_ view: NSView, _ point: NSPoint, of source: NSView) -> NSView? {
    view.superview.flatMap { view.hitTest($0.convert(point, from: source)) }
  }

  /// 中の部品の、ボタン上の位置
  private func frame(_ part: NSView, in button: SettingsButton) throws -> NSRect {
    try #require(part.isDescendant(of: button))
    return button.convert(part.bounds, from: part)
  }

  // MARK: - 配置

  private func sidebar(_ panel: PanelController) throws -> NSView {
    try #require(panel.controller.groupList.superview)
  }

  private func place(_ view: NSView, in target: NSView) throws -> NSRect {
    let parent = try #require(view.superview)
    return parent.convert(view.alignmentRect(forFrame: view.frame), to: target)
  }

  private func isNear(_ first: CGFloat, _ second: CGFloat) -> Bool { abs(first - second) < 0.5 }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }

  /// ボタンの 6 pt 上の、高さ 1 の線
  private func divider(_ panel: PanelController) throws -> NSView {
    let sidebar = try sidebar(panel)
    let lines = try descendants(of: panel.controller.view).filter { view in
      guard !view.isDescendant(of: panel.controller.groupList), !view.isDescendant(of: panel.controller.settingsButton) else { return false }
      let rect = try place(view, in: sidebar)
      return isNear(rect.height, 1) && isNear(rect.minY, 42) && rect.minX < 170 && rect.maxX > 10
    }
    try #require(lines.count == 1)
    return lines[0]
  }

  @Test(arguments: WindowStyle.Theme.allCases, [NSSize(width: 720, height: 460), NSSize(width: 600, height: 360)])
  func staysBelowAScrollingGroupList(theme: WindowStyle.Theme, size: NSSize) throws {
    for number in 1...20 { _ = try store.addGroup(name: "グループ\(number)", icon: "folder") }
    let panel = panel(theme)
    let controller = panel.controller
    try #require(controller.view.window).setContentSize(size)
    controller.view.layoutSubtreeIfNeeded()
    #expect(controller.view.frame.size == size)
    let button = try placedButton(panel)
    let sidebar = try sidebar(panel)
    #expect(!sidebar.isFlipped)
    let list = controller.groupList, table = list.table
    #expect(table.frame.height > list.contentView.bounds.height)

    let expected = NSRect(x: 10, y: 8, width: 160, height: 28)
    #expect(try place(button, in: sidebar) == expected)
    _ = try divider(panel)
    #expect(isNear(try place(list, in: sidebar).minY, 43))

    while model.scope != .history { model.perform(.nextScope) }
    controller.view.layoutSubtreeIfNeeded()
    let history = table.rect(ofRow: table.numberOfRows - 1)
    #expect(table.selectedRow == table.numberOfRows - 1)
    #expect(table.visibleRect.contains(history))
    #expect(table.convert(history, to: sidebar).minY >= 42.5)
    #expect(try place(button, in: sidebar) == expected)
  }

  // MARK: - 中身

  @Test(arguments: WindowStyle.Theme.allCases)
  func showsAnIconTheNameAndTheKey(theme: WindowStyle.Theme) throws {
    let button = try placedButton(panel(theme))
    #expect(button.label.stringValue == L10n.text("menu.settings"))
    #expect(button.shortcut.stringValue == "⌘,")
    #expect(button.icon.image != nil)
    let parts = try [button.icon, button.label, button.shortcut].map { try frame($0, in: button) }
    for part in parts {
      #expect(!part.isEmpty)
      #expect(button.bounds.contains(part))
    }
    #expect(parts[0].maxX <= parts[1].minX)
    #expect(parts[1].maxX <= parts[2].minX)
    for part in [button.icon, button.label, button.shortcut] { #expect(!part.isHiddenOrHasHiddenAncestor) }
    // 省略されない名前の幅
    #expect(button.label.frame.width >= button.label.intrinsicContentSize.width - 0.5)
  }

  @Test func explainsItselfInATooltip() {
    #expect(L10n.text("action.openSettings") != "action.openSettings")
    #expect(panel().controller.settingsButton.toolTip == L10n.text("action.openSettings") + " ⌘,")
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func isSpokenAsOneButton(theme: WindowStyle.Theme) throws {
    let button = try placedButton(panel(theme))
    for part in [button.icon, button.label, button.shortcut] { try #require(part.isDescendant(of: button)) }
    var opened = 0
    model.onOpenSettings = { opened += 1 }

    // 読み上げ機能に届く要素
    let elements = NSAccessibility.unignoredChildren(from: [button]).compactMap { $0 as? any NSAccessibilityProtocol }
    try #require(elements.count == 1)
    let element = elements[0]
    #expect(element.accessibilityRole() == .button)
    #expect(element.accessibilityLabel() == L10n.text("settings.title"))
    #expect(element.accessibilityHelp() == L10n.text("action.openSettings"))
    #expect(NSAccessibility.unignoredChildren(from: element.accessibilityChildren() ?? []).isEmpty)
    _ = element.accessibilityPerformPress()
    #expect(opened == 1)
  }

  // MARK: - 押す操作

  @Test(arguments: WindowStyle.Theme.allCases)
  func opensSettingsOncePerPress(theme: WindowStyle.Theme) throws {
    let button = try placedButton(panel(theme))
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    button.performClick(nil)
    #expect(opened == 1)
  }

  @Test(arguments: [(WindowStyle.Theme.simple, WindowStyle.Theme.drawer), (.drawer, .simple)])
  func stillWorksAfterChangingTheTheme(from: WindowStyle.Theme, to: WindowStyle.Theme) throws {
    let panel = panel(from)
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    panel.style.theme = to
    try placedButton(panel).performClick(nil)
    #expect(opened == 1)
  }

  @Test(arguments: Edit.allCases)
  func savesTheTextBeingEditedBeforeLeaving(edit: Edit) throws {
    let panel = panel()
    let controller = panel.controller
    let button = try placedButton(panel)
    var opened = 0
    model.onOpenSettings = {
      panel.close()
      opened += 1
    }
    let id = model.rows[0].id
    let editor = controller.items.editor
    switch edit {
    case .item, .emptiedBody:
      model.perform(.editBody)
      editor.nameField.stringValue = "直した名前"
      editor.bodyView.string = edit == .item ? "直した中身" : "  "
    case .newItem:
      model.perform(.newItem)
      editor.bodyView.string = "新しい中身"
    case .group:
      model.select(scope: .group(mail.id))
      model.beginRenamingGroup()
      try #require(controller.groupList.editingField).stringValue = "手紙"
    }

    button.performClick(nil)

    #expect(opened == 1)
    #expect(model.editing == nil)
    switch edit {
    case .item, .emptiedBody:
      #expect(try store.item(id)?.name == "直した名前")
      #expect(try store.item(id)?.body == (edit == .item ? "直した中身" : "中身"))
    case .newItem: #expect(try store.rows(in: .all, query: "新しい中身").count == 1)
    case .group: #expect(try store.groups().map(\.name) == ["手紙"])
    }
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func keepsTheTextWhenSavingFails(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let controller = panel.controller
    let button = try placedButton(panel)
    var opened = 0
    model.onOpenSettings = {
      panel.close()
      opened += 1
    }
    let id = model.rows[0].id
    let editor = controller.items.editor
    model.perform(.editBody)
    editor.nameField.stringValue = "直した名前"
    editor.bodyView.string = "直した中身"
    try store.queue.write { try $0.execute(sql: "CREATE TRIGGER fail BEFORE UPDATE ON item BEGIN SELECT RAISE(ABORT, ''); END") }

    button.performClick(nil)

    #expect(opened == 1)
    #expect(model.editing == .item(id, .body))
    #expect(editor.nameField.stringValue == "直した名前")
    #expect(editor.bodyView.string == "直した中身")
    #expect(model.status?.isError == true)
    #expect(controller.statusLabel.stringValue == L10n.text("status.saveFailed"))
    #expect(try store.item(id)?.body == "中身")
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func firstClickOnlyClosesTheActionList(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let controller = panel.controller
    let button = try placedButton(panel)
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    model.perform(.showActions)
    try #require(controller.isPickerOpen)
    controller.view.layoutSubtreeIfNeeded()
    let window = try #require(controller.view.window)
    // 重ねた一覧に隠れない左端
    let point = button.convert(NSPoint(x: 8, y: button.bounds.midY), to: nil)

    window.sendEvent(try #require(NSEvent.mouseEvent(
      with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    #expect(!controller.isPickerOpen)
    #expect(opened == 0)

    button.performClick(nil)
    #expect(opened == 1)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func draggingTheButtonDoesNotMoveTheWindow(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let view = panel.controller.view
    let button = try placedButton(panel)
    #expect(!button.mouseDownCanMoveWindow)
    #expect(hit(view, NSPoint(x: button.bounds.midX, y: button.bounds.midY), of: button) === button)
    for part in [button.icon, button.label, button.shortcut] {
      let rect = try frame(part, in: button)
      #expect(hit(view, NSPoint(x: rect.midX, y: rect.midY), of: button) === button)
    }
    #expect(try divider(panel).mouseDownCanMoveWindow)
    #expect(view.mouseDownCanMoveWindow)
  }

  @Test func neverTakesTheKeyboard() throws {
    let panel = panel()
    let button = try placedButton(panel)
    #expect(button.refusesFirstResponder)
    let window = try #require(panel.controller.view.window)
    let tab = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
    for expected in [Focus.items, .groups, .search] {
      #expect(panel.controller.handle(tab))
      #expect(model.focus == expected)
      #expect(window.firstResponder !== button)
    }
  }

  // MARK: - ポインタ

  private func crossing(_ type: NSEvent.EventType) throws -> NSEvent {
    try #require(NSEvent.enterExitEvent(
      with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      eventNumber: 0, trackingNumber: 0, userData: nil))
  }

  @Test func remembersThePointerOverIt() throws {
    let button = try placedButton(panel())
    button.mouseEntered(with: try crossing(.mouseEntered))
    #expect(button.isHovered)
    button.mouseExited(with: try crossing(.mouseExited))
    #expect(!button.isHovered)
  }

  @Test func watchesThePointerWhileAnotherAppIsActive() throws {
    let button = try placedButton(panel())
    button.updateTrackingAreas()
    let wanted: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways]
    #expect(button.trackingAreas.contains { area in
      area.options.isSuperset(of: wanted) && (area.options.contains(.inVisibleRect) || area.rect == button.bounds)
    })
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func closingTheWindowForgetsThePointer(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let button = try placedButton(panel)
    button.isHovered = true
    _ = try render(panel.controller.view)
    panel.close()
    #expect(!button.isHovered)
    try expectLook(panel, .away, set: false)
  }

  // MARK: - 色

  /// 画面の外に等倍で描いた絵
  private func render(_ view: NSView) throws -> NSBitmapImageRep {
    let image = try #require(NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height), bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
      .retagging(with: .sRGB))
    view.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: image) }
    return image
  }

  private func pixel(_ view: NSView, at point: NSPoint, of source: NSView) throws -> NSColor {
    let target = view.convert(point, from: source)
    let y = view.isFlipped ? target.y : view.bounds.height - target.y
    return try #require(try render(view).colorAt(x: Int(target.x), y: Int(y)))
  }

  private func resolved(_ color: NSColor, in view: NSView) throws -> NSColor {
    var result: NSColor?
    view.effectiveAppearance.performAsCurrentDrawingAppearance { result = color.usingColorSpace(.sRGB) }
    return try #require(result)
  }

  private func parts(_ color: NSColor) -> [CGFloat] { [color.redComponent, color.greenComponent, color.blueComponent] }

  private func isSame(_ first: NSColor, _ second: NSColor) -> Bool {
    zip(parts(first) + [first.alphaComponent], parts(second) + [second.alphaComponent]).allSatisfy { abs($0 - $1) < 0.01 }
  }

  /// 名前とキーの間の、背景だけの点
  private func gap(_ button: SettingsButton) throws -> NSPoint {
    let label = try frame(button.label, in: button), shortcut = try frame(button.shortcut, in: button)
    try #require(shortcut.minX - label.maxX >= 2)
    return NSPoint(x: (label.maxX + shortcut.minX) / 2, y: button.bounds.midY)
  }

  private func expectLook(_ panel: PanelController, _ pointer: Pointer, set: Bool = true) throws {
    let button = try placedButton(panel)
    if set {
      if pointer == .over { button.mouseEntered(with: try crossing(.mouseEntered)) } else { button.mouseExited(with: try crossing(.mouseExited)) }
      button.isHighlighted = pointer == .down
    }
    let view = panel.controller.view
    let point = try gap(button)
    let background = try pixel(view, at: point, of: button)
    let alone = try pixel(button, at: point, of: button)
    let corner = try #require(try render(button).colorAt(x: 0, y: 0))

    let drawer = panel.style.theme == .drawer
    let colors = Palette.drawer.sidebar
    let text = drawer ? colors.text : .labelColor
    let icon = drawer ? colors.icon : .controlAccentColor
    let quiet = drawer ? colors.secondaryText : .secondaryLabelColor
    let shortcut = pointer == .away ? quiet : text
    for (actual, expected, name) in [
      (button.label.textColor, text, "名前"), (button.icon.contentTintColor, icon, "アイコン"), (button.shortcut.textColor, shortcut, "キー"),
    ] {
      let actual = try resolved(try #require(actual, "\(name)"), in: button)
      #expect(isSame(actual, try resolved(expected, in: button)), "\(name)")
    }

    let tint: CGFloat = switch pointer {
    case .away: 0
    case .over: drawer ? 0.12 : 0.07
    case .down: drawer ? 0.20 : 0.13
    }
    #expect(abs(alone.alphaComponent - tint) < 0.01, "背景の濃さ")
    #expect(corner.alphaComponent < 0.01, "角の丸み")
    if drawer {
      let base = parts(try resolved(Palette.drawer.sidebarBackground, in: button))
      let over = parts(try resolved(colors.text, in: button))
      let mixed = zip(base, over).map { $0 + ($1 - $0) * tint }
      #expect(zip(parts(background), mixed).allSatisfy { abs($0 - $1) < 0.015 }, "背景の色")
    } else if pointer != .away {
      let expected = parts(try resolved(.labelColor, in: button))
      #expect(zip(parts(alone), expected).allSatisfy { abs($0 - $1) < 0.1 }, "背景の色味")
    }
  }

  @Test(arguments: WindowStyle.Theme.allCases, [WindowStyle.Brightness.light, .dark])
  func colorsFollowThePointer(theme: WindowStyle.Theme, brightness: WindowStyle.Brightness) throws {
    let panel = panel(theme, brightness)
    for pointer in [Pointer.away, .over, .down, .away] { try expectLook(panel, pointer) }
  }

  @Test(arguments: WindowStyle.Theme.allCases, Pointer.allCases)
  func colorsChangeWithTheBrightnessOnTheSameScreen(theme: WindowStyle.Theme, pointer: Pointer) throws {
    let panel = panel(theme, .light)
    let controller = panel.controller
    try expectLook(panel, pointer)
    panel.style.brightness = .dark
    #expect(panel.controller === controller)
    try expectLook(panel, pointer, set: false)
    panel.style.brightness = .light
    try expectLook(panel, pointer, set: false)
  }

  @Test(arguments: [WindowStyle.Brightness.light, .dark], Pointer.allCases)
  func drawerColorsAreEasyToRead(brightness: WindowStyle.Brightness, pointer: Pointer) throws {
    let panel = panel(.drawer, brightness)
    let button = try placedButton(panel)
    if pointer == .over { button.mouseEntered(with: try crossing(.mouseEntered)) }
    button.isHighlighted = pointer == .down
    let background = try pixel(panel.controller.view, at: try gap(button), of: button)
    for (color, minimum, name) in [(button.label.textColor, 4.5, "名前"), (button.shortcut.textColor, 4.5, "キー"), (button.icon.contentTintColor, 3, "アイコン")] {
      let color = try resolved(try #require(color, "\(name)"), in: button)
      #expect(contrast(color, background) >= minimum, "\(name)")
    }
  }

  /// WCAG の、明るさの比
  private func contrast(_ first: NSColor, _ second: NSColor) -> CGFloat {
    let values = [first, second].map(luminance).sorted()
    return (values[1] + 0.05) / (values[0] + 0.05)
  }

  private func luminance(_ color: NSColor) -> CGFloat {
    let linear = parts(color).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722
  }

  // MARK: - 操作の一覧

  private func arrange(_ situation: Situation) throws {
    model.resetForOpening()
    switch situation {
    case .item: break
    case .group:
      model.select(scope: .group(mail.id))
      model.focus = .groups
    case .history: model.select(scope: .history)
    case .emptyGroup:
      let empty = try store.addGroup(name: "空", icon: "folder")
      model.reload()
      model.select(scope: .group(empty.id))
    case .noResults: model.setQuery("無い語")
    case .noAccess:
      model.canReadClipboard = { false }
      model.select(scope: .history)
    }
  }

  @Test(arguments: Situation.allCases)
  func actionListEndsWithSettings(situation: Situation) throws {
    try arrange(situation)
    var shown: [PickerEntry] = []
    model.onShowPicker = { entries, _ in shown = entries }
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    let base = model.actionEntries()

    model.perform(.showActions)

    #expect(shown.map(\.title) == base.map(\.title) + [L10n.text("menu.settings")])
    #expect(shown.map(\.shortcut) == base.map(\.shortcut) + ["⌘,"])
    #expect(model.actionListEntries().map(\.title) == shown.map(\.title))
    shown.last?.run()
    #expect(opened == 1)
  }

  @Test(arguments: [true, false])
  func settingsCanBeFoundByTyping(canRead: Bool) {
    model.canReadClipboard = { canRead }
    model.resetForOpening()
    var shown: [PickerEntry] = []
    model.onShowPicker = { entries, _ in shown = entries }
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    model.perform(.showActions)

    let picker = PickerState(entries: shown)
    picker.filter = L10n.text("settings.title")

    let privacy = canRead ? [] : [L10n.text("history.openSettings")]
    #expect(picker.visible.map(\.title) == privacy + [L10n.text("menu.settings")])
    picker.move(by: privacy.count)
    picker.runSelected()
    #expect(opened == 1)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func lastRowOfTheActionListOpensSettings(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    var opened = 0
    model.onOpenSettings = { opened += 1 }
    func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
      #expect(panel.controller.handle(try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))))
    }
    try press("k", 40, .command)
    for _ in 0..<20 { try press("\u{F701}", 125) }
    try press("\r", 36)
    #expect(!panel.controller.isPickerOpen)
    #expect(opened == 1)
  }

  // MARK: - 操作の一覧の高さ

  private func pickerParts(_ panel: PanelController) throws -> (picker: PickerView, table: NSTableView) {
    panel.controller.view.layoutSubtreeIfNeeded()
    let picker = try #require(descendants(of: panel.controller.view).lazy.compactMap { $0 as? PickerView }.first)
    let table = try #require(descendants(of: picker).lazy.compactMap { $0 as? NSTableView }.first)
    return (picker, table)
  }

  private func resize(_ panel: PanelController, to size: NSSize) throws {
    try #require(panel.controller.view.window).setContentSize(size)
    panel.controller.view.layoutSubtreeIfNeeded()
    #expect(panel.controller.view.frame.size == size)
  }

  /// 並び順「手動」の登録項目で開く、操作の一覧
  private func openItemActions(canRead: Bool) {
    model.canReadClipboard = { canRead }
    model.select(scope: .group(mail.id))
    model.perform(.showActions)
  }

  private func showsWholeRow(_ table: NSTableView, _ row: Int) -> Bool {
    let visible = table.visibleRect, rect = table.rect(ofRow: row)
    return rect.minY >= visible.minY - 0.5 && rect.maxY <= visible.maxY + 0.5
  }

  /// 一覧の下端が、下の段の区切り線より上
  private func staysAboveTheFooter(_ picker: PickerView, _ panel: PanelController) throws -> Bool {
    let view = panel.controller.view
    try #require(!view.isFlipped)
    // 左の一覧の下端と、区切り線の上端は同じ高さ
    let line = try place(try sidebar(panel), in: view).minY
    return try place(picker, in: view).minY >= line - 0.5
  }

  @Test(arguments: WindowStyle.Theme.allCases, [true, false])
  func actionListShowsItsLastRowAtTheUsualSize(theme: WindowStyle.Theme, canRead: Bool) throws {
    let panel = panel(theme)
    try resize(panel, to: NSSize(width: 720, height: 460))
    openItemActions(canRead: canRead)
    let (picker, table) = try pickerParts(panel)
    try #require(table.numberOfRows > 0)
    #expect(table.numberOfRows == (canRead ? 10 : 11))
    #expect(table.selectedRow == 0)
    #expect(showsWholeRow(table, 0))
    #expect(showsWholeRow(table, table.numberOfRows - 1))
    #expect(try staysAboveTheFooter(picker, panel))
  }

  @Test(arguments: WindowStyle.Theme.allCases, [true, false])
  func actionListScrollsInsideTheSmallestWindow(theme: WindowStyle.Theme, canRead: Bool) throws {
    let panel = panel(theme)
    try resize(panel, to: NSSize(width: 600, height: 360))
    openItemActions(canRead: canRead)
    let (picker, table) = try pickerParts(panel)
    #expect(!panel.controller.view.isFlipped)
    #expect(try staysAboveTheFooter(picker, panel))
    try #require(table.numberOfRows > 0)
    let down = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125))
    for _ in 1..<table.numberOfRows { #expect(panel.controller.handle(down)) }
    #expect(table.numberOfRows == (canRead ? 10 : 11))
    #expect(table.selectedRow == table.numberOfRows - 1)
    #expect(showsWholeRow(table, table.numberOfRows - 1))
  }

  @Test(arguments: WindowStyle.Theme.allCases, [NSSize(width: 600, height: 360), NSSize(width: 720, height: 460), NSSize(width: 720, height: 900)])
  func longListStaysWithinItsLimit(theme: WindowStyle.Theme, size: NSSize) throws {
    let panel = panel(theme)
    try resize(panel, to: size)
    model.onShowPicker(model.iconEntries(for: mail), nil)
    let (picker, table) = try pickerParts(panel)
    #expect(table.numberOfRows == model.iconEntries(for: mail).count)
    let rect = try place(picker, in: panel.controller.view)
    #expect(rect.height <= 362)
    #expect(try staysAboveTheFooter(picker, panel))
  }

  @Test(arguments: WindowStyle.Theme.allCases, [2, 3])
  func shortListKeepsItsHeightInTheSmallestWindow(theme: WindowStyle.Theme, count: Int) throws {
    let panel = panel(theme)
    try resize(panel, to: NSSize(width: 600, height: 360))
    model.onShowPicker((1...count).map { PickerEntry(title: "項目\($0)") {} }, nil)
    let (picker, table) = try pickerParts(panel)
    #expect(table.numberOfRows == count)
    #expect(isNear(try place(picker, in: panel.controller.view).height, picker.preferredHeight))
  }

  @Test func onlyTheActionListOffersSettings() {
    let panel = panel()
    var shown: [String] = []
    model.onShowPicker = { entries, _ in shown = entries.map(\.title) }
    let settings = L10n.text("menu.settings")

    model.perform(.showActions)
    #expect(shown.contains(settings))
    model.perform(.pickGroup)
    #expect(!shown.isEmpty && !shown.contains(settings))
    #expect(!model.iconEntries(for: mail).map(\.title).contains(settings))
    let itemMenu = panel.controller.items.table.menuEntries(1).map(\.title)
    #expect(!itemMenu.isEmpty && !itemMenu.contains(settings))
    let groupMenu = panel.controller.groupList.menuEntries(1).map(\.title)
    #expect(!groupMenu.isEmpty && !groupMenu.contains(settings))
  }
}
