import AppKit
import CopemaneCore

/// 名前と中身の一覧。
@MainActor
final class ItemTableView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
  static let dragType = NSPasteboard.PasteboardType("io.github.woodpeckeer.copemane.item")
  private static let rowHeight: CGFloat = 30
  private static let headerHeight: CGFloat = 24

  private enum Line { case draft, header(Int64), item(Int) }

  static func draggedIDs(_ pasteboard: NSPasteboard) -> [Int64] {
    (pasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: dragType).flatMap(Int64.init) }
  }

  var onDraggingChange: (Bool) -> Void = { _ in }

  /// 上に別の一覧が重なっている間は、選んだ行の色を弱める。
  var isCovered = false {
    didSet { if isCovered != oldValue { reload() } }
  }

  let table = FocusableTableView()
  let editor: ItemEditor
  private let model: MainModel
  private let palette: Palette?
  private var isSyncing = false
  private var lines: [Line] = []
  private var lineOfItem: [Int64: Int] = [:]
  private let thumbnails = NSCache<NSNumber, NSImage>()

  init(model: MainModel, palette: Palette?) {
    self.model = model
    self.palette = palette
    editor = ItemEditor(palette: palette)
    super.init(frame: .zero)
    documentView = table
    hasVerticalScroller = true
    autohidesScrollers = true
    drawsBackground = true
    backgroundColor = palette?.contentBackground ?? .controlBackgroundColor

    table.addTableColumn(NSTableColumn(identifier: .init("item")))
    table.headerView = nil
    table.rowHeight = Self.rowHeight
    table.style = .plain
    if let palette {
      table.backgroundColor = palette.contentBackground
      table.selectionHighlightStyle = .none
    }
    table.intercellSpacing = .zero
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    table.allowsEmptySelection = true
    table.allowsMultipleSelection = true
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(clickRow)
    table.doubleAction = #selector(doubleClickRow)
    table.registerForDraggedTypes([Self.dragType])
    table.setAccessibilityLabel(L10n.text("item.list"))
    table.menuEntries = { [weak self] row in self?.menuEntries(row) ?? [] }
    table.endEditing = { [weak self] row in self?.endEditing(selecting: row) ?? false }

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
    buildLines()
    table.reloadData()
    isSyncing = false
    syncSelection()
    updateNumbers()
  }

  func syncSelection() {
    isSyncing = true
    defer { isSyncing = false }
    defer { showCursor() }
    guard let index = tableRow(for: model.cursorID), model.editing == nil else { return table.deselectAll(nil) }
    let selected = IndexSet(model.selectedIDs.compactMap(tableRow))
    if table.selectedRowIndexes != selected { table.selectRowIndexes(selected, byExtendingSelection: false) }
    // グループの先頭の行なら、見出しも見せる。
    if index > 0, case .header = lines[index - 1] { table.scrollRowToVisible(index - 1) }
    table.scrollRowToVisible(index)
  }

  /// 矢印の位置を示す枠
  private func showCursor() {
    let isVisible = model.editing == nil && (model.hasMultipleSelection || model.cursorID != model.selectedID)
    let cursor = isVisible ? tableRow(for: model.cursorID) : nil
    table.enumerateAvailableRowViews { view, row in (view as? EmphasizedRowView)?.hasCursor = row == cursor }
  }

  private func buildLines() {
    lines = hasDraftRow ? [.draft] : []
    lineOfItem = [:]
    for (index, item) in model.rows.enumerated() {
      if model.startsSection(at: index) { lines.append(.header(item.groupID)) }
      lineOfItem[item.id] = lines.count
      lines.append(.item(index))
    }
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
      let image = model.editingImageRow
      editor.leading = ItemCell.leading(hasHeaders: hasHeaders)
      editor.load(name: model.draftName, body: model.draftBody, image: image?.image, thumbnail: image.flatMap(thumbnail))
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

  /// ⌘1 の対象になる項目
  var firstVisibleItem: Int {
    let first = firstVisibleRow
    for case .item(let index) in lines.dropFirst(first) { return index }
    return 0
  }

  private var firstVisibleRow: Int {
    let visible = contentView.bounds
    let first = table.row(at: NSPoint(x: 1, y: visible.minY + 1))
    guard first >= 0 else { return 0 }
    return table.rect(ofRow: first).midY < visible.minY ? first + 1 : first
  }

  @objc private func updateNumbers() {
    let first = firstVisibleItem
    table.enumerateAvailableRowViews { view, row in
      (view.view(atColumn: 0) as? ItemCell)?.number = number(of: row, first: first)
    }
  }

  private func number(of row: Int, first: Int) -> Int? {
    guard let index = itemIndex(at: row), (first..<first + 9).contains(index) else { return nil }
    return index - first + 1
  }

  // MARK: - 行の対応

  /// 新しく作っている途中は、先頭に編集の欄を 1 行足す。
  private var hasDraftRow: Bool {
    if case .item(nil, _) = model.editing { true } else { false }
  }

  private var hasHeaders: Bool { !model.rows.isEmpty && model.startsSection(at: 0) }

  private var editingRow: Int? {
    guard case .item(let id, _) = model.editing else { return nil }
    return id == nil ? 0 : tableRow(for: id)
  }

  func tableRow(for id: Int64?) -> Int? {
    id.flatMap { lineOfItem[$0] }
  }

  private func itemIndex(at row: Int) -> Int? {
    guard lines.indices.contains(row), case .item(let index) = lines[row], model.rows.indices.contains(index) else { return nil }
    return index
  }

  private func itemRow(at row: Int) -> ItemRow? { itemIndex(at: row).map { model.rows[$0] } }

  /// 画面に出た行の分だけを、保存データから読む。
  private func thumbnail(of item: ItemRow) -> NSImage? {
    guard item.image != nil else { return nil }
    let key = NSNumber(value: item.id)
    if let image = thumbnails.object(forKey: key) { return image }
    guard let image = model.thumbnail(of: item.id).flatMap(NSImage.init(data:)) else { return nil }
    thumbnails.setObject(image, forKey: key)
    return image
  }

  func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    if row == editingRow { return editor.height(in: tableView.bounds.width) }
    if case .header = lines[row] { return Self.headerHeight }
    return itemRow(at: row)?.image == nil ? Self.rowHeight : ItemCell.imageHeight
  }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    if row == editingRow { return NSTableRowView() }
    if case .header = lines[row] { return NSTableRowView() }
    let view = EmphasizedRowView(isStrong: model.focus != .groups && !isCovered, colors: palette?.items, cursorColor: palette?.cursorFrame)
    view.hasCursor = (model.hasMultipleSelection || model.cursorID != model.selectedID) && row == tableRow(for: model.cursorID)
    return view
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    if row == editingRow { return editor }
    if case .header(let id) = lines[row] { return SectionHeader(title: model.name(of: .group(id)), icon: model.groups.first { $0.id == id }?.icon ?? "tray", hasLine: row > 0, palette: palette) }
    guard let item = itemRow(at: row) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("cell")
    let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? ItemCell ?? ItemCell(colors: palette?.items)
    cell.identifier = identifier
    cell.show(item, thumbnail: thumbnail(of: item), spokenLabel: model.spokenLabel(for: item))
    cell.leading = ItemCell.leading(hasHeaders: hasHeaders)
    cell.number = number(of: row, first: firstVisibleItem)
    cell.onUse = { [weak self] in self?.use(item.id) }
    return cell
  }

  func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
    let selectable = proposed.filteredIndexSet { $0 != editingRow && itemIndex(at: $0) != nil }
    return selectable.isEmpty ? table.selectedRowIndexes : selectable
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard !isSyncing, let last = itemRow(at: table.selectedRow)?.id else { return }
    let selected = Set(table.selectedRowIndexes.compactMap { itemRow(at: $0)?.id })
    let pressed = table.pressedRow.flatMap { itemRow(at: $0)?.id }
    table.pressedRow = nil
    model.select(rowIDs: selected, cursor: pressed ?? last)
  }

  // MARK: - クリック

  /// 最後のクリックで押した項目と欄。欄の外を押したら nil。
  private var clickedItemField: (id: Int64, field: MainModel.Field)?

  @objc private func clickRow() {
    clickedItemField = nil
    // ⌘・⇧ を押したクリックの除外
    guard let event = NSApp.currentEvent, event.modifierFlags.isDisjoint(with: [.command, .shift]) else { return }
    handleClick(row: table.clickedRow, at: table.convert(event.locationInWindow, from: nil))
  }

  func handleClick(row: Int, at point: NSPoint) {
    clickedItemField = nil
    guard row != editingRow || row < 0, let item = itemRow(at: row),
      let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ItemCell
    else { return model.commitEdit() }
    let field = cell.field(at: cell.convert(point, from: table))
    if model.editing != nil {
      model.commitEdit()
      guard model.editing == nil else { return }
    }
    model.select(rowID: item.id)
    // グループを操作した直後でも、⌘⌫ などのキー操作の対象を、クリックした項目にする。
    if model.focus == .groups { model.focus = .items }
    clickedItemField = field.map { (item.id, $0) }
  }

  @objc private func doubleClickRow() {
    if table.isDoubleClick { handleDoubleClick() } else { clickRow() }
  }

  /// 1 回目に押した項目の編集。開いていた編集の欄が 1 回目で閉じて行がずれるため、2 回目の位置は使わない。
  func handleDoubleClick() {
    guard let (id, field) = clickedItemField else { return }
    clickedItemField = nil
    model.select(rowID: id)
    model.focus = .items
    model.perform(field == .name ? .editName : .editBody)
  }

  private func endEditing(selecting row: Int) -> Bool {
    guard model.editing != nil, row != editingRow, let id = itemRow(at: row)?.id else { return false }
    if model.finishEditing() { model.select(rowID: id) }
    return true
  }

  private func use(_ id: Int64) {
    guard model.finishEditing() else { return }
    model.select(rowID: id)
    model.perform(.use)
  }

  private func menuEntries(_ row: Int) -> [PickerEntry] {
    if lines.indices.contains(row), case .header = lines[row] { return [] }
    let id = itemRow(at: row)?.id
    guard row != editingRow || row < 0, model.finishEditing() else { return [] }
    if let id, !model.selectedIDs.contains(id) { model.select(rowID: id) }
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
    guard model.canReorder, info.draggingSource as? NSTableView === table, Self.draggedIDs(info.draggingPasteboard).count == 1 else { return [] }
    tableView.setDropRow(row, dropOperation: .above)
    return .move
  }

  func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
    guard let id = info.draggingPasteboard.string(forType: Self.dragType).flatMap(Int64.init) else { return false }
    model.moveItem(id, toRow: row)
    return true
  }
}

/// 「すべて」の中の、グループの見出し。
private final class SectionHeader: NSTableCellView {
  init(title: String, icon: String, hasLine: Bool, palette: Palette?) {
    super.init(frame: .zero)
    let image = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage())
    image.symbolConfiguration = .init(pointSize: 11, weight: .medium)
    image.contentTintColor = palette?.heading ?? .heading
    let label = NSTextField(labelWithString: title)
    label.font = .systemFont(ofSize: 11, weight: .semibold)
    label.textColor = palette?.heading ?? .heading
    label.lineBreakMode = .byTruncatingTail
    let line = separatorLine(palette)
    line.isHidden = !hasLine
    for view in [image, label, line] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    NSLayoutConstraint.activate([
      image.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 15),
      image.centerYAnchor.constraint(equalTo: centerYAnchor),
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26),
      label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      line.topAnchor.constraint(equalTo: topAnchor),
      line.leadingAnchor.constraint(equalTo: leadingAnchor),
      line.trailingAnchor.constraint(equalTo: trailingAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
    setAccessibilityRoleDescription(L10n.text("item.heading"))
    setAccessibilityLabel(title)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// 名前、中身、行数、載せるボタンを並べた 1 行。
@MainActor
final class ItemCell: NSTableCellView, SelectionColoring {
  static let leading: CGFloat = 34
  static let imageHeight: CGFloat = 48

  static func leading(hasHeaders: Bool) -> CGFloat { leading + (hasHeaders ? 12 : 0) }

  static func thumbnailFrame(x: CGFloat, in bounds: NSRect) -> NSRect {
    // 文字の欄の余白に合わせた位置
    NSRect(origin: NSPoint(x: (x + 2).rounded(), y: ((bounds.height - ThumbnailView.size.height) / 2).rounded()), size: ThumbnailView.size)
  }

  static func nameWidth(in width: CGFloat) -> CGFloat { min(max(width * 0.32, 120), 240) }

  var onUse: () -> Void = {}
  var leading = ItemCell.leading {
    didSet { if leading != oldValue { needsLayout = true } }
  }
  var number: Int? {
    didSet { numberLabel.stringValue = number.map { "⌘\($0)" } ?? "" }
  }

  private let numberLabel = NSTextField(labelWithString: "")
  private let nameLabel = NSTextField(labelWithString: "")
  private let bodyLabel = NSTextField(labelWithString: "")
  private let linesLabel = NSTextField(labelWithString: "")
  private let thumbnailView = ThumbnailView()
  var thumbnail: NSImage? { thumbnailView.image }
  private let useButton = NSButton()
  private let colors: Palette.Rows?

  init(colors: Palette.Rows?) {
    self.colors = colors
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
    for view in [numberLabel, nameLabel, thumbnailView, bodyLabel, linesLabel, useButton] { addSubview(view) }
    updateColors()
    show(.none)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func show(_ item: ItemRow, thumbnail: NSImage?, spokenLabel: String) {
    nameLabel.stringValue = item.name
    bodyLabel.stringValue = item.preview.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacing(/\s*\n\s*/, with: " ")
    linesLabel.stringValue = item.lineCount > 1 ? L10n.text("item.lines", item.lineCount) : ""
    thumbnailView.show(thumbnail, of: item.image)
    if let image = item.image {
      bodyLabel.stringValue = item.name == image.sizeText ? "" : image.sizeText
      linesLabel.stringValue = image.byteText
    }
    setAccessibilityElement(true)
    setAccessibilityRole(.staticText)
    setAccessibilityLabel(spokenLabel)
    needsLayout = true
  }

  /// ダブルクリックで編集に入る欄。余白なら nil。
  func field(at point: NSPoint) -> MainModel.Field? {
    if !nameLabel.stringValue.isEmpty, (nameLabel.frame.minX...nameLabel.frame.maxX).contains(point.x) { return .name }
    guard thumbnailView.isHidden else { return nil }
    return (bodyLabel.frame.minX...bodyLabel.frame.maxX).contains(point.x) ? .body : nil
  }

  @objc private func use() { onUse() }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { updateColors() }
  }

  func show(_ selection: RowSelection) {
    guard let colors else { return }
    nameLabel.textColor = colors.text(selection)
    for label in [numberLabel, bodyLabel, linesLabel] { label.textColor = colors.secondaryText(selection) }
    useButton.contentTintColor = colors.secondaryText(selection)
    thumbnailView.isEmphasized = selection == .strong
  }

  private func updateColors() {
    guard colors == nil else { return }
    let color: NSColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor.withAlphaComponent(0.85) : .secondaryLabelColor
    for label in [numberLabel, bodyLabel, linesLabel] { label.textColor = color }
    thumbnailView.isEmphasized = backgroundStyle == .emphasized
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
    place(nameLabel, x: leading, width: nameWidth, height: 17)
    var bodyX = leading + (nameWidth > 0 ? nameWidth + 10 : 0)
    if !thumbnailView.isHidden {
      thumbnailView.frame = Self.thumbnailFrame(x: bodyX, in: bounds)
      bodyX += ThumbnailView.size.width + 8
    }
    place(bodyLabel, x: bodyX, width: bounds.width - 44 - linesWidth - bodyX, height: 16)
  }
}

/// クリックではキー入力の対象にならず、takeFocus を呼んだときだけ対象になる一覧。
final class FocusableTableView: NSTableView {
  /// 編集の欄は、1 回のクリックで入力を始める。
  override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
    if let view = responder as? NSView, view.enclosingItemEditor != nil { return true }
    return super.validateProposedFirstResponder(responder, for: event)
  }

  var menuEntries: (Int) -> [PickerEntry] = { _ in [] }
  /// 編集中に別の項目を押したら、true を返す。
  var endEditing: (Int) -> Bool = { _ in false }
  private var acceptsFocus = false
  /// 押した行。選択に反映したら nil に戻す。
  var pressedRow: Int?
  /// 最後のクリックが、⌘・⇧ を押さないダブルクリックで、1 回目もこの一覧に届いていたか。
  private(set) var isDoubleClick = false
  private var lastUnmodifiedPressTime: TimeInterval?

  override func mouseDown(with event: NSEvent) {
    let isModified = !event.modifierFlags.isDisjoint(with: [.command, .shift])
    let row = row(at: convert(event.locationInWindow, from: nil))
    // 操作の一覧（⌘K）を 1 回目で閉じると、項目の一覧には 2 回目だけが届く。
    isDoubleClick = !isModified && event.clickCount == 2
      && lastUnmodifiedPressTime.map { event.timestamp - $0 <= NSEvent.doubleClickInterval } == true
    lastUnmodifiedPressTime = isModified ? nil : event.timestamp
    if isModified, endEditing(row) { return }
    pressedRow = row
    super.mouseDown(with: event)
  }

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

private extension NSView {
  var enclosingItemEditor: ItemEditor? {
    sequence(first: self, next: \.superview).lazy.compactMap { $0 as? ItemEditor }.first
  }
}
