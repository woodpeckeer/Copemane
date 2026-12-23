import AppKit
import HikidashiCore

/// 名前と中身の一覧。
@MainActor
final class ItemTableView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
  static let dragType = NSPasteboard.PasteboardType("io.github.woodpeckeer.hikidashi.item")
  private static let rowHeight: CGFloat = 30

  var onDraggingChange: (Bool) -> Void = { _ in }

  /// 上に別の一覧が重なっている間は、選んだ行の色を弱める。
  var isCovered = false {
    didSet { if isCovered != oldValue { reload() } }
  }

  let table = FocusableTableView()
  let editor = ItemEditor()
  private let model: MainModel
  private var isSyncing = false

  init(model: MainModel) {
    self.model = model
    super.init(frame: .zero)
    documentView = table
    hasVerticalScroller = true
    autohidesScrollers = true
    drawsBackground = true
    backgroundColor = .controlBackgroundColor

    table.addTableColumn(NSTableColumn(identifier: .init("item")))
    table.headerView = nil
    table.rowHeight = Self.rowHeight
    table.style = .plain
    table.intercellSpacing = .zero
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    table.allowsEmptySelection = true
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(clickRow)
    table.registerForDraggedTypes([Self.dragType])
    table.setAccessibilityLabel(L10n.text("item.body.placeholder"))
    table.menuEntries = { [weak self] row in self?.menuEntries(row) ?? [] }

    editor.onFocus = { [weak model] in model?.editingFieldDidFocus($0) }
    editor.onHeightChange = { [weak self] in self?.updateEditorHeight() }

    contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(updateNumbers), name: NSView.boundsDidChangeNotification, object: contentView)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  // MARK: - 画面の更新

  func reload() {
    isSyncing = true
    table.reloadData()
    isSyncing = false
    syncSelection()
    updateNumbers()
  }

  func syncSelection() {
    isSyncing = true
    defer { isSyncing = false }
    guard let index = tableRow(for: model.selectedID), model.editing == nil else { return table.deselectAll(nil) }
    table.selectRowIndexes([index], byExtendingSelection: false)
    table.scrollRowToVisible(index)
  }

  private var shownEditing: Int64??

  /// 編集の対象が変わったときだけ欄を作り直す。
  func syncEditing() {
    guard case .item(let id, let field) = model.editing else {
      shownEditing = nil
      return
    }
    if shownEditing != .some(id) {
      shownEditing = .some(id)
      editor.load(name: model.draftName, body: model.draftBody)
      reload()
      if id == nil { table.scrollRowToVisible(0) }
      table.layoutSubtreeIfNeeded()
    }
    editor.focus(field)
  }

  func readDraft() {
    guard shownEditing != nil else { return }
    model.draftName = editor.nameField.stringValue
    model.draftBody = editor.bodyView.string
  }

  func insertNewline() { editor.insertNewline() }

  private func updateEditorHeight() {
    guard let row = editingRow else { return }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0
      table.noteHeightOfRows(withIndexesChanged: [row])
    }
  }

  /// 見えている一番上の行。⌘1 で選ぶ行になる。
  var firstVisibleRow: Int {
    let visible = contentView.bounds
    let first = table.row(at: NSPoint(x: 1, y: visible.minY + 1))
    guard first >= 0 else { return 0 }
    return table.rect(ofRow: first).midY < visible.minY ? first + 1 : first
  }

  @objc private func updateNumbers() {
    let first = firstVisibleRow
    table.enumerateAvailableRowViews { view, row in
      (view.view(atColumn: 0) as? ItemCell)?.number = number(of: row, first: first)
    }
  }

  private func number(of row: Int, first: Int) -> Int? {
    (first..<first + 9).contains(row) ? row - first + 1 : nil
  }

  // MARK: - 行の対応

  /// 新しく作っている途中は、先頭に編集の欄を 1 行足す。
  private var hasDraftRow: Bool {
    if case .item(nil, _) = model.editing { true } else { false }
  }

  private var editingRow: Int? {
    guard case .item(let id, _) = model.editing else { return nil }
    return id == nil ? 0 : tableRow(for: id)
  }

  private func tableRow(for id: Int64?) -> Int? {
    model.rows.firstIndex { $0.id == id }.map { $0 + (hasDraftRow ? 1 : 0) }
  }

  private func itemRow(at row: Int) -> ItemRow? {
    let index = row - (hasDraftRow ? 1 : 0)
    return model.rows.indices.contains(index) ? model.rows[index] : nil
  }

  func numberOfRows(in tableView: NSTableView) -> Int { model.rows.count + (hasDraftRow ? 1 : 0) }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    row == editingRow ? editor.height(in: tableView.bounds.width) : Self.rowHeight
  }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    row == editingRow ? NSTableRowView() : EmphasizedRowView(isStrong: model.focus != .groups && !isCovered)
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    if row == editingRow { return editor }
    guard let item = itemRow(at: row) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("cell")
    let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? ItemCell ?? ItemCell()
    cell.identifier = identifier
    cell.show(item, spokenLabel: model.spokenLabel(for: item))
    cell.number = number(of: row, first: firstVisibleRow)
    cell.onUse = { [weak self] in self?.use(item.id) }
    return cell
  }

  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { row != editingRow }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard !isSyncing, let item = itemRow(at: table.selectedRow) else { return }
    model.select(rowID: item.id)
  }

  // MARK: - クリック

  @objc private func clickRow() {
    guard let event = NSApp.currentEvent else { return }
    handleClick(row: table.clickedRow, at: table.convert(event.locationInWindow, from: nil))
  }

  func handleClick(row: Int, at point: NSPoint) {
    guard row != editingRow || row < 0, let item = itemRow(at: row),
      let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ItemCell
    else { return model.commitEdit() }
    let field = cell.field(at: cell.convert(point, from: table))
    if model.editing != nil {
      model.commitEdit()
      guard model.editing == nil else { return }
    }
    model.select(rowID: item.id)
    guard item.isRegistered, let field else { return }
    model.focus = .items
    model.perform(field == .name ? .editName : .editBody)
  }

  private func use(_ id: Int64) {
    guard model.finishEditing() else { return }
    model.select(rowID: id)
    model.perform(.use(plainText: false))
  }

  private func menuEntries(_ row: Int) -> [PickerEntry] {
    guard row != editingRow || row < 0, model.finishEditing() else { return [] }
    if let item = itemRow(at: row) { model.select(rowID: item.id) }
    model.focus = .items
    return model.actionEntries()
  }

  // MARK: - ドラッグ

  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
    guard model.editing == nil, let item = itemRow(at: row) else { return nil }
    let writer = NSPasteboardItem()
    writer.setString(String(item.id), forType: Self.dragType)
    return writer
  }

  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
    onDraggingChange(true)
  }

  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    onDraggingChange(false)
  }

  func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
    guard model.canReorder, info.draggingSource as? NSTableView === table else { return [] }
    tableView.setDropRow(row, dropOperation: .above)
    return .move
  }

  func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
    guard let id = info.draggingPasteboard.string(forType: Self.dragType).flatMap(Int64.init) else { return false }
    model.moveItem(id, toRow: row)
    return true
  }
}

/// 名前、中身、行数、載せるボタンを並べた 1 行。
@MainActor
final class ItemCell: NSTableCellView {
  static let leading: CGFloat = 34

  static func nameWidth(in width: CGFloat) -> CGFloat { min(max(width * 0.32, 120), 240) }

  var onUse: () -> Void = {}
  var number: Int? {
    didSet { numberLabel.stringValue = number.map { "⌘\($0)" } ?? "" }
  }

  private let numberLabel = NSTextField(labelWithString: "")
  private let nameLabel = NSTextField(labelWithString: "")
  private let bodyLabel = NSTextField(labelWithString: "")
  private let linesLabel = NSTextField(labelWithString: "")
  private let useButton = NSButton()

  init() {
    super.init(frame: .zero)
    numberLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
    bodyLabel.font = ItemEditor.bodyFont
    linesLabel.font = .systemFont(ofSize: 11)
    linesLabel.alignment = .right
    for label in [nameLabel, bodyLabel] {
      label.lineBreakMode = .byTruncatingTail
      label.cell?.usesSingleLineMode = true
    }
    useButton.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: L10n.text("item.use"))
    useButton.toolTip = L10n.text("item.use")
    useButton.isBordered = false
    useButton.refusesFirstResponder = true
    useButton.target = self
    useButton.action = #selector(use)
    for view in [numberLabel, nameLabel, bodyLabel, linesLabel, useButton] { addSubview(view) }
    updateColors()
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func show(_ item: ItemRow, spokenLabel: String) {
    nameLabel.stringValue = item.name
    bodyLabel.stringValue = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacing(/\s*\n\s*/, with: " ")
    linesLabel.stringValue = item.lineCount > 1 ? L10n.text("item.lines", item.lineCount) : ""
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
    setAccessibilityLabel(spokenLabel)
    needsLayout = true
  }

  /// クリックで編集に入る欄。余白なら nil。
  func field(at point: NSPoint) -> MainModel.Field? {
    if !nameLabel.stringValue.isEmpty, (nameLabel.frame.minX...nameLabel.frame.maxX).contains(point.x) { return .name }
    return (bodyLabel.frame.minX...bodyLabel.frame.maxX).contains(point.x) ? .body : nil
  }

  @objc private func use() { onUse() }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { updateColors() }
  }

  private func updateColors() {
    let color: NSColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor.withAlphaComponent(0.85) : .secondaryLabelColor
    for label in [numberLabel, bodyLabel, linesLabel] { label.textColor = color }
  }

  override func layout() {
    super.layout()
    func place(_ view: NSView, x: CGFloat, width: CGFloat, height: CGFloat) {
      view.frame = NSRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: max(width, 0), height: height)
    }
    place(numberLabel, x: 6, width: 26, height: 14)
    place(useButton, x: bounds.width - 32, width: 24, height: 22)
    let linesWidth: CGFloat = linesLabel.stringValue.isEmpty ? 0 : 56
    place(linesLabel, x: bounds.width - 36 - linesWidth, width: linesWidth, height: 14)

    // 名前が無い行は、中身を名前の位置から出す。
    let nameWidth = nameLabel.stringValue.isEmpty ? 0 : Self.nameWidth(in: bounds.width)
    place(nameLabel, x: Self.leading, width: nameWidth, height: 17)
    let bodyX = Self.leading + (nameWidth > 0 ? nameWidth + 10 : 0)
    place(bodyLabel, x: bodyX, width: bounds.width - 44 - linesWidth - bodyX, height: 16)
  }
}

/// クリックではキー入力の対象にならず、takeFocus を呼んだときだけ対象になる一覧。
final class FocusableTableView: NSTableView {
  var menuEntries: (Int) -> [PickerEntry] = { _ in [] }
  private var acceptsFocus = false

  override var acceptsFirstResponder: Bool { acceptsFocus }

  func takeFocus() {
    acceptsFocus = true
    window?.makeFirstResponder(self)
    acceptsFocus = false
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let entries = menuEntries(row(at: convert(event.locationInWindow, from: nil)))
    guard !entries.isEmpty else { return nil }
    let menu = NSMenu()
    for entry in entries { menu.addItem(EntryMenuItem(entry)) }
    return menu
  }
}

private final class EntryMenuItem: NSMenuItem {
  private let entry: PickerEntry

  @MainActor init(_ entry: PickerEntry) {
    self.entry = entry
    super.init(title: entry.title, action: #selector(run), keyEquivalent: "")
    target = self
    badge = entry.shortcut.map { NSMenuItemBadge(string: $0) }
  }

  @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

  @objc @MainActor private func run() { entry.run() }
}
