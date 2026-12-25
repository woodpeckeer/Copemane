import AppKit
import CopemaneCore

/// 左の一覧。
@MainActor
final class GroupListView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
  enum Entry: Equatable { case scope(ListScope), draft, add, separator }

  private static let dragType = NSPasteboard.PasteboardType("io.github.woodpeckeer.copemane.group")

  var onDraggingChange: (Bool) -> Void = { _ in }

  let table = FocusableTableView()
  private let model: MainModel
  private let palette: Palette?
  private var isSyncing = false
  private(set) weak var editingField: NSTextField?

  init(model: MainModel, palette: Palette?) {
    self.model = model
    self.palette = palette
    super.init(frame: .zero)
    documentView = table
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true

    table.addTableColumn(NSTableColumn(identifier: .init("group")))
    table.headerView = nil
    table.rowHeight = 28
    table.style = .sourceList
    if palette != nil { table.selectionHighlightStyle = .none }
    table.backgroundColor = .clear
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(clickRow)
    table.doubleAction = #selector(doubleClickRow)
    table.registerForDraggedTypes([ItemTableView.dragType, Self.dragType])
    table.setAccessibilityLabel(L10n.text("group.list"))
    table.menuEntries = { [weak self] row in self?.menuEntries(row) ?? [] }
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  // MARK: - 画面の更新

  var entries: [Entry] {
    let groups = model.groups.map { Entry.scope(.group($0.id)) }
    let draft: [Entry] = model.editing == .group(nil) ? [.draft] : []
    return [.scope(.all)] + groups + draft + [.scope(.group(ItemGroup.ungroupedID)), .add, .separator, .scope(.history)]
  }

  func reload() {
    isSyncing = true
    defer { isSyncing = false }
    table.reloadData()
    guard let row = entries.firstIndex(of: .scope(model.scope)) else { return }
    table.selectRowIndexes([row], byExtendingSelection: false)
    table.scrollRowToVisible(row)
  }

  func syncEditing() {
    guard case .group = model.editing else { return }
    editingField = nil
    reload()
    guard let row = entries.firstIndex(where: isEditing) else { return }
    table.scrollRowToVisible(row)
    _ = table.view(atColumn: 0, row: row, makeIfNecessary: true)
    window?.makeFirstResponder(editingField)
  }

  private func isEditing(_ entry: Entry) -> Bool {
    switch (model.editing, entry) {
    case (.group(nil), .draft): true
    case (.group(let id?), .scope(.group(let entryID))): id == entryID
    default: false
    }
  }

  // MARK: - 行

  func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { entries[row] == .separator ? 12 : 28 }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    EmphasizedRowView(isStrong: model.focus == .groups, colors: palette?.sidebar, isInset: true)
  }

  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
    if case .scope = entries[row] { true } else { false }
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let entry = entries[row]
    switch entry {
    case .separator:
      guard let palette else { return separatorLine(nil) }
      return SeparatorCell(palette)
    case .draft: return cell(title: "", icon: MainModel.defaultGroupIcon, isEditing: true)
    case .add:
      let cell = cell(title: L10n.text("group.add"), icon: "plus", isEditing: false)
      cell.dim(shortcut: "⇧⌘N")
      return cell
    case .scope(let scope): return cell(title: model.name(of: scope), icon: icon(of: scope), isEditing: isEditing(entry))
    }
  }

  private func icon(of scope: ListScope) -> String {
    switch scope {
    case .all: "square.stack"
    case .history: "clock"
    case .group(let id): model.groups.first { $0.id == id }?.icon ?? "tray"
    }
  }

  private func cell(title: String, icon: String, isEditing: Bool) -> GroupCell {
    let label = isEditing ? NSTextField(string: model.draftName) : NSTextField(labelWithString: title)
    label.lineBreakMode = .byTruncatingTail
    label.cell?.usesSingleLineMode = true
    if isEditing {
      label.placeholderString = L10n.text("group.new.name")
      label.cell?.isScrollable = true
      label.delegate = self
      editingField = label
    }
    return GroupCell(label: label, icon: icon, palette: palette)
  }

  func readDraft() {
    guard case .group = model.editing, let editingField else { return }
    model.draftName = editingField.stringValue
  }

  // MARK: - クリック

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard !isSyncing, entries.indices.contains(table.selectedRow), case .scope(let scope) = entries[table.selectedRow] else { return }
    model.select(scope: scope)
    // 編集を保存できず移らなかったときは、選択を元の行に合わせる。
    if model.scope != scope { reload() }
  }

  @objc private func clickRow() {
    guard entries.indices.contains(table.clickedRow) else { return }
    if entries[table.clickedRow] == .add { model.perform(.newGroup) }
  }

  @objc private func doubleClickRow() {
    guard entries.indices.contains(table.clickedRow), case .scope(.group) = entries[table.clickedRow] else { return }
    model.beginRenamingGroup()
  }

  func menuEntries(_ row: Int) -> [PickerEntry] {
    guard entries.indices.contains(row), case .scope(let scope) = entries[row] else { return [] }
    if scope != model.scope { model.select(scope: scope) }
    guard model.finishEditing() else { return [] }
    model.focus = .groups
    return model.actionEntries()
  }

  // MARK: - ドラッグ

  /// 項目を落とせる行なら、移し先のグループの番号を返す。
  func dropTarget(row: Int) -> Int64? {
    guard entries.indices.contains(row), case .scope(let scope) = entries[row] else { return nil }
    return switch scope {
    case .all: nil
    case .group(let id): id
    case .history: ItemGroup.unregisteredID
    }
  }

  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
    guard model.editing == nil, case .scope(.group(let id)) = entries[row], id != ItemGroup.ungroupedID else { return nil }
    let writer = NSPasteboardItem()
    writer.setString(String(id), forType: Self.dragType)
    return writer
  }

  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
    onDraggingChange(true)
  }

  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    onDraggingChange(false)
  }

  func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
    if info.draggingPasteboard.availableType(from: [Self.dragType]) != nil {
      guard !model.groups.isEmpty else { return [] }
      tableView.setDropRow(min(max(row, 1), model.groups.count + 1), dropOperation: .above)
      return .move
    }
    let pointed = table.row(at: table.convert(info.draggingLocation, from: nil))
    guard dropTarget(row: pointed) != nil else { return [] }
    tableView.setDropRow(pointed, dropOperation: .on)
    return .move
  }

  func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
    let pasteboard = info.draggingPasteboard
    if let id = pasteboard.string(forType: Self.dragType).flatMap(Int64.init) {
      model.moveGroup(id, toRow: row - 1)
      return true
    }
    let ids = ItemTableView.draggedIDs(pasteboard)
    guard !ids.isEmpty, let target = dropTarget(row: row) else { return false }
    model.move(rowIDs: ids, to: target)
    return true
  }
}

/// アイコンと名前を並べた 1 行。
private final class GroupCell: NSTableCellView, SelectionColoring {
  private let label: NSTextField
  private let image: NSImageView
  private let colors: Palette.Rows?
  private let dragBackground: NSColor?
  private var isDimmed = false

  init(label: NSTextField, icon: String, palette: Palette?) {
    self.label = label
    image = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage())
    colors = palette?.sidebar
    dragBackground = palette?.sidebarBackground
    super.init(frame: .zero)
    var field: NSView = label
    // textField につなぐと、文字の色が上書きされる。
    if let palette {
      if label.isEditable { field = FieldFrame(label, palette: palette, radius: 5) }
    } else {
      imageView = image
      textField = label
    }
    for view in [image, field] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    NSLayoutConstraint.activate([
      image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      image.widthAnchor.constraint(equalToConstant: 18),
      image.centerYAnchor.constraint(equalTo: centerYAnchor),
      field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
      field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    show(.none)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  /// 並べ替えの間、ポインタに付いて動く絵
  override var draggingImageComponents: [NSDraggingImageComponent] {
    guard let dragBackground else { return super.draggingImageComponents }
    let background = NSDraggingImageComponent(key: .init("background"))
    background.frame = bounds
    background.contents = NSImage(size: bounds.size, flipped: false) {
      dragBackground.setFill()
      NSBezierPath(roundedRect: $0, xRadius: 8, yRadius: 8).fill()
      return true
    }
    let parts: [(NSDraggingItem.ImageComponentKey, NSView)] = [(.icon, image), (.label, label)]
    return [background] + parts.compactMap { key, view in
      guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
      view.cacheDisplay(in: view.bounds, to: picture)
      let component = NSDraggingImageComponent(key: key)
      component.frame = convert(view.bounds, from: view)
      component.contents = NSImage(size: view.bounds.size, flipped: false) { picture.draw(in: $0) }
      return component
    }
  }

  /// 名前を薄くし、右端にキーを出す。
  func dim(shortcut: String) {
    isDimmed = true
    let key = NSTextField(labelWithString: shortcut)
    key.font = .systemFont(ofSize: 11)
    key.textColor = colors?.secondaryText ?? .secondaryLabelColor
    key.translatesAutoresizingMaskIntoConstraints = false
    addSubview(key)
    NSLayoutConstraint.activate([
      key.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
      key.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    if colors == nil { label.textColor = .secondaryLabelColor }
    show(.none)
  }

  func show(_ selection: RowSelection) {
    guard let colors else { return }
    if !label.isEditable { label.textColor = isDimmed ? colors.secondaryText : colors.text(selection) }
    image.contentTintColor = isDimmed ? colors.secondaryText : colors.icon(selection)
  }
}

/// 行の高さの中央に引く区切り線。
private final class SeparatorCell: NSView {
  init(_ palette: Palette) {
    super.init(frame: .zero)
    let line = ColorView(palette.sidebar.weakBackground, height: 1)
    line.translatesAutoresizingMaskIntoConstraints = false
    addSubview(line)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(equalTo: leadingAnchor),
      line.trailingAnchor.constraint(equalTo: trailingAnchor),
      line.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
