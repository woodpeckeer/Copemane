import AppKit
@testable import CopemaneCore
import Testing
@testable import Copemane

@MainActor
@Suite struct WindowStyleTests {
  let defaults = MemoryDefaults()
  let store: Store
  let model: MainModel
  let mail: ItemGroup

  init() throws {
    store = try Store.inMemory()
    mail = try store.addGroup(name: "メール", icon: "envelope")
    for name in ["一", "二", "三"] { _ = try store.addItem(name: name, body: name + "の値", to: mail.id) }
    _ = try store.addItem(name: "", body: "履歴の文字", to: ItemGroup.unregisteredID)
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .withUniqueName())
  }

  private func settings() -> AppSettings { AppSettings(defaults: defaults, recorder: HistoryRecorder(store: store)) }
  private func panel(_ theme: WindowStyle.Theme = .simple, _ brightness: WindowStyle.Brightness = .system) -> PanelController {
    let panel = PanelController(model: model, defaults: defaults, style: WindowStyle(theme: theme, brightness: brightness))
    model.resetForOpening()
    panel.controller.view.layoutSubtreeIfNeeded()
    return panel
  }

  // MARK: - 設定

  @Test func startsWithTheSystemLook() {
    #expect(settings().style == WindowStyle(theme: .simple, brightness: .system))
  }

  @Test func theStyleSurvivesRelaunch() {
    settings().style = WindowStyle(theme: .drawer, brightness: .dark)
    #expect(settings().style == WindowStyle(theme: .drawer, brightness: .dark))
  }

  @Test func unknownSavedValuesFallBack() {
    defaults.set("sepia", forKey: "windowTheme")
    defaults.set(3, forKey: "windowBrightness")
    #expect(settings().style == WindowStyle())
  }

  @Test func changingTheStyleLeavesTheRulesAlone() {
    let settings = settings()
    var told: [WindowStyle] = []
    settings.onStyleChange = { told.append($0) }
    settings.onChange = { Issue.record("記録の設定は変わっていない") }
    settings.style.theme = .drawer
    #expect(told == [WindowStyle(theme: .drawer)])
  }

  @Test func everyChoiceHasItsName() {
    let keys = WindowStyle.Theme.allCases.map { "settings.theme.\($0.rawValue)" }
      + WindowStyle.Brightness.allCases.map { "settings.brightness.\($0.rawValue)" }
    for key in keys { #expect(L10n.text(key) != key) }
  }

  // MARK: - 窓への反映

  /// 窓の、左の一覧と右の表の背景の色
  private func backgrounds(_ panel: PanelController) throws -> [NSColor] {
    let view = panel.controller.view
    view.layoutSubtreeIfNeeded()
    let width = Int(view.bounds.width), height = Int(view.bounds.height)
    let image = try #require(NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB))
    view.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: image) }
    return try [90, 500].map { try #require(image.colorAt(x: $0, y: 400)) }
  }
  private func isClose(_ color: NSColor, _ hex: UInt32) -> Bool {
    let parts = [color.redComponent, color.greenComponent, color.blueComponent]
    return zip(parts, [16, 8, 0]).allSatisfy { abs($0 - CGFloat(hex >> UInt32($1) & 255) / 255) < 0.02 }
  }

  @Test(arguments: [(WindowStyle.Brightness.light, UInt32(0x7C2F16), UInt32(0xFFFBF2)), (.dark, 0x58210F, 0x1D120D)])
  func theDrawerColorsAppearWithoutRelaunching(brightness: WindowStyle.Brightness, sidebar: UInt32, content: UInt32) throws {
    let panel = panel(.simple, brightness)
    let before = try backgrounds(panel)
    #expect(!isClose(before[0], sidebar))
    panel.style.theme = .drawer
    let colors = try backgrounds(panel)
    #expect(isClose(colors[0], sidebar))
    #expect(isClose(colors[1], content))
    panel.style.theme = .simple
    #expect(try backgrounds(panel) == before)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func brightnessAppliesToEveryTheme(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let window = try #require(panel.controller.view.window)
    #expect(window.appearance == nil)
    panel.style.brightness = .dark
    #expect(panel.controller.view.effectiveAppearance.name == .darkAqua)
    panel.style.brightness = .light
    #expect(panel.controller.view.effectiveAppearance.name == .aqua)
    panel.style.brightness = .system
    #expect(window.appearance == nil)
  }

  @Test func aFixedBrightnessIsUsedByTheNextOpening() throws {
    let panel = panel(.drawer, .light)
    panel.style.brightness = .dark
    model.resetForOpening()
    #expect(isClose(try backgrounds(panel)[1], 0x1D120D))
    let system = NSApplication.shared.appearance
    defer { NSApplication.shared.appearance = system }
    NSApplication.shared.appearance = NSAppearance(named: .aqua)
    #expect(isClose(try backgrounds(panel)[1], 0x1D120D))
    panel.style.brightness = .system
    #expect(isClose(try backgrounds(panel)[1], 0xFFFBF2))
    NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
    #expect(isClose(try backgrounds(panel)[1], 0x1D120D))
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func theBodyFieldKeepsItsBorderAfterDrawing(theme: WindowStyle.Theme) async throws {
    let panel = panel(theme, .light)
    let palette = panel.style.palette
    let focused = palette?.focusRing ?? .keyboardFocusIndicatorColor
    func expectBorder(_ color: NSColor, _ width: CGFloat) async throws {
      try await Task.sleep(for: .milliseconds(100))
      let scroll = try #require(panel.controller.items.editor.bodyView.enclosingScrollView)
      let border = try #require(scroll.layer?.borderColor)
      var expected: CGColor?
      scroll.effectiveAppearance.performAsCurrentDrawingAppearance { expected = color.cgColor }
      #expect(border == expected)
      #expect(scroll.layer?.borderWidth == width)
    }
    model.perform(.editBody)
    try await expectBorder(focused, 3)
    panel.style.brightness = .dark
    try await expectBorder(focused, 3)
    model.perform(.switchEditField)
    try await expectBorder(palette?.fieldBorder ?? .separatorColor, 1)
  }

  @Test func onlyTheThemeRebuildsTheWindow() {
    let panel = panel(.drawer)
    let controller = panel.controller
    panel.style.brightness = .dark
    #expect(panel.controller === controller)
    panel.style.theme = .simple
    #expect(panel.controller !== controller)
  }

  @Test func theOldContentIsReleased() async throws {
    let panel = panel()
    weak var old: MainViewController?
    autoreleasepool {
      old = panel.controller
      panel.style.theme = .drawer
    }
    for _ in 0..<50 where old != nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(old == nil)
  }

  @Test func onlyTheWindowChanges() {
    let panel = panel()
    panel.style = WindowStyle(theme: .drawer, brightness: .dark)
    #expect(NSApplication.shared.appearance == nil)
  }

  // MARK: - 途中の状態

  @Test func changingTheThemeKeepsWhereYouAre() throws {
    let panel = panel()
    let window = try #require(panel.controller.view.window)
    window.setContentSize(NSSize(width: 800, height: 500))
    model.select(scope: .group(mail.id))
    model.setQuery("値")
    model.perform(.selectNext)
    let selected = model.selectedID
    panel.style.theme = .drawer
    let controller = panel.controller
    controller.view.layoutSubtreeIfNeeded()
    #expect(controller.view.window === window)
    #expect(controller.view.frame.size == NSSize(width: 800, height: 500))
    #expect(controller.searchField.stringValue == "値")
    #expect(model.selectedID == selected)
    #expect(controller.items.table.selectedRowIndexes == [try #require(controller.items.tableRow(for: selected))])
    #expect(controller.groupList.entries[controller.groupList.table.selectedRow] == .scope(.group(mail.id)))
    #expect(controller.handle(key(125)))
    #expect(model.selectedID != selected)
  }
  private func key(_ code: UInt16) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
  }

  @Test func theMouseWorksAfterChangingTheTheme() throws {
    let panel = panel()
    panel.style.theme = .drawer
    let controller = panel.controller
    controller.view.layoutSubtreeIfNeeded()
    let table = controller.items.table
    let cell = try #require(table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? ItemCell)
    cell.layoutSubtreeIfNeeded()
    controller.items.handleClick(row: 1, at: table.convert(NSPoint(x: cell.leading + 5, y: cell.bounds.midY), from: cell))
    controller.items.handleDoubleClick()
    #expect(model.editing == .item(model.rows[0].id, .name))
    model.perform(.cancelEdit)

    #expect(controller.items.table.menuEntries(1).isEmpty == false)
    model.perform(.showActions)
    #expect(controller.isPickerOpen)
    let window = try #require(controller.view.window)
    window.sendEvent(try #require(NSEvent.mouseEvent(
      with: .leftMouseDown, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    #expect(!controller.isPickerOpen)
  }

  @Test func draggingWorksAfterChangingTheTheme() throws {
    let panel = panel()
    let work = try store.addGroup(name: "仕事", icon: "folder")
    model.reload()
    panel.style.theme = .drawer
    let controller = panel.controller
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let list = controller.groupList, items = controller.items

    let writer = try #require(list.tableView(list.table, pasteboardWriterForRow: 2) as? NSPasteboardItem)
    pasteboard.clearContents()
    pasteboard.writeObjects([writer])
    let group = DragInfo(ids: nil, pasteboard: pasteboard)
    #expect(list.tableView(list.table, validateDrop: group, proposedRow: 1, proposedDropOperation: .above) == .move)
    #expect(list.tableView(list.table, acceptDrop: group, row: 1, dropOperation: .above))
    #expect(model.groups.map(\.id) == [work.id, mail.id])

    model.select(scope: .group(mail.id))
    let ids = model.rows.map(\.id)
    let item = DragInfo(ids: [ids[2]], pasteboard: pasteboard, source: items.table)
    #expect(items.tableView(items.table, validateDrop: item, proposedRow: 0, proposedDropOperation: .above) == .move)
    #expect(items.tableView(items.table, acceptDrop: item, row: 0, dropOperation: .above))
    #expect(model.rows.map(\.id) == [ids[2], ids[0], ids[1]])
    #expect(list.tableView(list.table, acceptDrop: item, row: 1, dropOperation: .on))
    #expect(try store.rows(in: .group(work.id), query: "").map(\.id) == [ids[2]])
  }

  @Test func doubleClickStillReachesTheGroupList() throws {
    let panel = panel()
    panel.style.theme = .drawer
    let list = panel.controller.groupList
    #expect(list.table.target === list)
    #expect(list.responds(to: try #require(list.table.doubleAction)))
    model.select(scope: .group(mail.id))
    model.beginRenamingGroup()
    #expect(list.editingField?.stringValue == "メール")
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func theClearButtonEmptiesTheSearch(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let field = panel.controller.searchField
    model.setQuery("一の値")
    model.onReload()
    panel.controller.view.layoutSubtreeIfNeeded()
    #expect(model.rows.count == 1)
    model.focus = .search
    panel.controller.moveFirstResponder()
    #expect(field.currentEditor() != nil)
    let button = try #require((field.cell as? NSSearchFieldCell)?.cancelButtonCell)
    #expect(NSApplication.shared.sendAction(try #require(button.action), to: button.target, from: field))
    #expect(field.stringValue.isEmpty)
    #expect(model.query.isEmpty)
    #expect(model.rows.count == 3)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func theEmptyPartsMoveTheWindow(theme: WindowStyle.Theme) throws {
    let controller = panel(theme).controller
    #expect(controller.view.mouseDownCanMoveWindow)
    #expect(try #require(controller.groupList.superview).mouseDownCanMoveWindow)
  }

  @Test(arguments: [(WindowStyle.Theme.simple, WindowStyle.Theme.drawer), (.drawer, .simple)])
  func changingTheThemeKeepsANewItem(from: WindowStyle.Theme, to: WindowStyle.Theme) throws {
    let panel = panel(from)
    model.perform(.newItem)
    panel.controller.items.editor.bodyView.string = "新しい値"
    panel.style.theme = to
    #expect(panel.controller.items.editor.bodyView.string == "新しい値")
    model.commitEdit()
    #expect(try store.rows(in: .all, query: "新しい値").count == 1)
  }

  @Test(arguments: [(WindowStyle.Theme.simple, WindowStyle.Theme.drawer), (.drawer, .simple)])
  func changingTheThemeKeepsTheTextBeingEdited(from: WindowStyle.Theme, to: WindowStyle.Theme) throws {
    let panel = panel(from)
    model.perform(.editBody)
    let id = try #require(model.selectedID)
    panel.controller.items.editor.nameField.stringValue = "入力中の名前"
    panel.controller.items.editor.bodyView.string = "入力中の値"
    panel.style.theme = to
    #expect(panel.controller.items.editor.nameField.stringValue == "入力中の名前")
    #expect(panel.controller.items.editor.bodyView.string == "入力中の値")
    #expect(panel.controller.view.window?.firstResponder === panel.controller.items.editor.bodyView)
    panel.controller.items.editor.bodyView.string += "と続き"
    model.commitEdit()
    #expect(model.editing == nil)
    #expect(try store.item(id)?.body == "入力中の値と続き")
  }

  @Test func changingTheThemeKeepsANewGroupAndItsError() throws {
    let panel = panel()
    model.perform(.newGroup)
    try #require(panel.controller.groupList.editingField).stringValue = "メール"
    model.commitEdit()
    let error = try #require(model.status)
    #expect(error.isError)
    panel.style.theme = .drawer
    #expect(panel.controller.groupList.editingField?.stringValue == "メール")
    #expect(panel.controller.statusLabel.stringValue.isEmpty == false)
    #expect(model.status?.isError == true)
  }

  @Test func changingTheThemeKeepsTheGroupNameBeingEdited() throws {
    let panel = panel()
    model.select(scope: .group(mail.id))
    model.beginRenamingGroup()
    try #require(panel.controller.groupList.editingField).stringValue = "手紙"
    panel.style.theme = .drawer
    #expect(panel.controller.groupList.editingField?.stringValue == "手紙")
    model.commitEdit()
    #expect(model.groups.map(\.name) == ["手紙"])
  }

  // MARK: - 引き出しの部品

  @Test func groupRowsKeepTheirPlaces() throws {
    func places(_ theme: WindowStyle.Theme) throws -> [[NSRect]] {
      let table = panel(theme).controller.groupList.table
      return try (0..<table.numberOfRows).map { row in
        let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))
        cell.layoutSubtreeIfNeeded()
        return cell is NSTableCellView ? [cell.frame] + cell.subviews.map(\.frame) : [cell.superview!.frame]
      }
    }
    #expect(try places(.drawer) == places(.simple))
  }

  /// 並べ替えの間、ポインタに付いて動く絵
  @Test(arguments: WindowStyle.Theme.allCases)
  func draggedGroupsShowTheirNameAndIcon(theme: WindowStyle.Theme) throws {
    let table = panel(theme).controller.groupList.table
    let cell = try #require(table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? NSTableCellView)
    cell.layoutSubtreeIfNeeded()
    let parts = Dictionary(uniqueKeysWithValues: cell.draggingImageComponents.map { ($0.key, $0) })
    for key in [NSDraggingItem.ImageComponentKey.icon, .label] {
      let picture = try #require((parts[key]?.contents as? NSImage)?.tiffRepresentation.flatMap(NSBitmapImageRep.init))
      let hasInk = (0..<picture.pixelsWide).contains { x in
        (0..<picture.pixelsHigh).contains { (picture.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.5 }
      }
      #expect(hasInk)
    }
  }

  @Test func theFieldsStayInPlace() throws {
    func places(_ theme: WindowStyle.Theme) -> [NSRect] {
      let controller = panel(theme).controller
      return [controller.items.frame, controller.groupList.superview!.frame]
    }
    #expect(places(.drawer) == places(.simple))
  }

  private func labels(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap(labels) + ((view as? NSTextField).map { [$0] } ?? [])
  }

  @Test func selectedRowsUseTheSelectionColors() throws {
    let panel = panel(.drawer)
    model.select(scope: .group(mail.id))
    let table = panel.controller.items.table
    func colors(_ row: Int) throws -> Set<NSColor> {
      Set(labels(in: try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))).compactMap(\.textColor))
    }
    let palette = Palette.drawer.items
    #expect(try colors(0) == [palette.strongText, palette.strongSecondaryText])
    #expect(try colors(1) == [palette.text, palette.secondaryText])
    model.perform(.selectNext)
    #expect(try colors(0) == [palette.text, palette.secondaryText])
    #expect(try colors(1) == [palette.strongText, palette.strongSecondaryText])
    model.focus = .groups
    #expect(try colors(1) == [palette.weakText])
  }

  @Test func groupRowsUseTheSidebarColors() throws {
    let panel = panel(.drawer)
    let table = panel.controller.groupList.table
    func color(_ row: Int) throws -> NSColor? {
      labels(in: try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))).first?.textColor
    }
    let palette = Palette.drawer.sidebar
    #expect(try color(0) == palette.weakText)
    #expect(try color(1) == palette.text)
    model.focus = .groups
    #expect(try color(0) == palette.strongText)
  }

  @Test func iconsFollowTheSelection() throws {
    let panel = panel(.drawer)
    model.select(scope: .group(mail.id))
    func icon(in view: NSView?) -> NSColor? {
      if let button = view as? NSButton { return button.contentTintColor }
      if let image = view as? NSImageView { return image.contentTintColor }
      return view?.subviews.lazy.compactMap(icon).first
    }
    func itemIcon(_ row: Int) -> NSColor? { icon(in: panel.controller.items.table.view(atColumn: 0, row: row, makeIfNecessary: true)) }
    func groupIcon(_ row: Int) -> NSColor? { icon(in: panel.controller.groupList.table.view(atColumn: 0, row: row, makeIfNecessary: true)) }
    let palette = Palette.drawer
    #expect(itemIcon(0) == palette.items.strongSecondaryText)
    #expect(itemIcon(1) == palette.items.secondaryText)
    #expect(groupIcon(1) == palette.sidebar.weakText)
    #expect(groupIcon(0) == palette.sidebar.icon)
    model.focus = .groups
    #expect(itemIcon(0) == palette.items.weakText)
    #expect(groupIcon(1) == palette.sidebar.strongText)
  }

  @Test func theErrorUsesTheThemeColor() {
    let panel = panel(.drawer)
    model.select(scope: .history)
    model.perform(.editName)
    #expect(model.status?.isError == true)
    #expect(panel.controller.statusLabel.textColor == Palette.drawer.error)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func editingMovesTheFocusToTheField(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let editor = panel.controller.items.editor
    model.perform(.editBody)
    #expect(panel.controller.view.window?.firstResponder === editor.bodyView)
    #expect(panel.controller.searchField.currentEditor() == nil)
    #expect(editor.bodyView.hasMarkedText() == false)
    editor.bodyView.setMarkedText("へんかん", selectedRange: NSRange(location: 4, length: 0), replacementRange: NSRange(location: 0, length: 0))
    #expect(editor.bodyView.hasMarkedText())
    editor.bodyView.unmarkText()
    model.editingFieldDidFocus(.name)
    editor.focus(.name)
    #expect(editor.nameField.currentEditor() != nil)
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func rowsAreSpokenTheSameWay(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let group = try #require(panel.controller.groupList.table.view(atColumn: 0, row: 1, makeIfNecessary: true))
    #expect(labels(in: group).map { $0.accessibilityValue() } == ["メール"])
    let item = try #require(panel.controller.items.table.view(atColumn: 0, row: 1, makeIfNecessary: true))
    #expect(item.accessibilityLabel() == model.spokenLabel(for: model.rows[0]))
    let search = try #require(panel.controller.searchField.cell)
    #expect(search.accessibilityRole() == .textField)
    #expect(search.accessibilitySubrole() == .searchField)
    #expect(search.accessibilityPlaceholderValue() == L10n.text("search.placeholder"))
  }

  @Test func theFieldFrameFollowsTheFocus() throws {
    let panel = panel(.drawer)
    let controller = panel.controller
    let frame = try #require(controller.searchField.superview as? FieldFrame)
    model.focus = .search
    controller.moveFirstResponder()
    #expect(frame.isFocused)
    frame.displayIfNeeded()
    frame.needsDisplay = false
    model.focus = .items
    #expect(frame.needsDisplay)
    #expect(!frame.isFocused)
  }

  /// 入力中の文字が、虫眼鏡と消すボタンに重ならない。
  @Test(arguments: WindowStyle.Theme.allCases)
  func typedTextStaysBetweenTheSearchButtons(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    let controller = panel.controller
    func searchFields(in view: NSView) -> [NSSearchField] {
      view.subviews.flatMap(searchFields) + ((view as? NSSearchField).map { [$0] } ?? [])
    }
    func check(_ field: NSSearchField) throws {
      controller.view.layoutSubtreeIfNeeded()
      let editor = try #require(field.currentEditor() as? NSTextView)
      editor.insertText("あ", replacementRange: NSRange(location: 0, length: 0))
      field.layoutSubtreeIfNeeded()
      let cell = try #require(field.cell as? NSSearchFieldCell)
      let clip = try #require(editor.superview)
      let text = clip.convert(clip.bounds, to: field)
      #expect(text.minX >= cell.searchButtonRect(forBounds: field.bounds).maxX - 3)
      #expect(text.maxX <= cell.cancelButtonRect(forBounds: field.bounds).minX + 3)
      #expect(!editor.drawsBackground)
    }
    model.focus = .search
    controller.moveFirstResponder()
    try check(controller.searchField)
    model.setQuery("")
    model.perform(.showActions)
    try check(try #require(searchFields(in: controller.view).first { $0 !== controller.searchField }))
  }

  @Test func hintsInEmptyFieldsUseTheThemeColor() throws {
    let panel = panel(.drawer)
    func check(_ field: NSTextField?, _ key: String) throws {
      let hint = try #require(field?.placeholderAttributedString)
      #expect(hint.string == L10n.text(key))
      #expect(hint.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == Palette.drawer.items.secondaryText)
    }
    try check(panel.controller.searchField, "search.placeholder")
    try check(panel.controller.items.editor.nameField, "item.name.placeholder")
    model.perform(.newGroup)
    try check(panel.controller.groupList.editingField, "group.new.name")
  }

  @Test(arguments: WindowStyle.Theme.allCases)
  func editedNamesDoNotCoverTheirFrame(theme: WindowStyle.Theme) throws {
    let panel = panel(theme)
    func editor(of field: NSTextField?) throws -> NSText { try #require(field?.currentEditor()) }
    model.perform(.newItem)
    panel.controller.view.layoutSubtreeIfNeeded()
    #expect(try !editor(of: panel.controller.items.editor.nameField).drawsBackground)
    model.perform(.cancelEdit)
    model.perform(.newGroup)
    panel.controller.view.layoutSubtreeIfNeeded()
    #expect(try !editor(of: panel.controller.groupList.editingField).drawsBackground)
  }

  // MARK: - 見分けやすさ

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func colorsAreEasyToTellApart(appearance: NSAppearance.Name) throws {
    let p = Palette.drawer
    let texts = [
      (p.items.text, p.contentBackground), (p.items.secondaryText, p.contentBackground), (p.heading, p.contentBackground),
      (p.items.text, p.windowBackground), (p.items.secondaryText, p.windowBackground), (p.error, p.windowBackground),
      (p.items.text, p.fieldBackground), (p.items.secondaryText, p.fieldBackground),
      (p.items.text, p.pickerBackground), (p.items.secondaryText, p.pickerBackground),
      (p.sidebar.text, p.sidebarBackground), (p.sidebar.secondaryText, p.sidebarBackground),
      (p.items.strongText, p.items.strongBackground), (p.items.strongSecondaryText, p.items.strongBackground),
      (p.items.weakText, p.items.weakBackground),
      (p.sidebar.strongText, p.sidebar.strongBackground), (p.sidebar.weakText, p.sidebar.weakBackground),
    ]
    let marks = [
      (p.items.strongBackground, p.contentBackground), (p.items.strongBackground, p.pickerBackground), (p.items.weakMark, p.contentBackground),
      (p.sidebar.strongBackground, p.sidebarBackground), (p.sidebar.weakMark, p.sidebarBackground), (p.sidebar.icon, p.sidebarBackground),
      (p.cursorFrame, p.contentBackground), (p.focusRing, p.windowBackground), (p.focusRing, p.contentBackground), (p.focusRing, p.fieldBackground),
      (p.focusRing, p.pickerBackground), (p.warning, p.windowBackground),
    ]
    try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
      for (index, pair) in texts.enumerated() { #expect(contrast(pair.0, pair.1) >= 4.5, "文字 \(index)") }
      for (index, pair) in marks.enumerated() { #expect(contrast(pair.0, pair.1) >= 3, "印 \(index)") }
    }
  }

  /// WCAG の、明るさの比
  private func contrast(_ first: NSColor, _ second: NSColor) -> CGFloat {
    let values = [first, second].map(luminance).sorted()
    return (values[1] + 0.05) / (values[0] + 0.05)
  }
  private func luminance(_ color: NSColor) -> CGFloat {
    let color = color.usingColorSpace(.sRGB)!
    let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return parts[0] * 0.2126 + parts[1] * 0.7152 + parts[2] * 0.0722
  }
}
