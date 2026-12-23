import AppKit
import HikidashiCore

/// 左の一覧。
@MainActor
final class GroupListView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
  enum Entry: Equatable { case scope(ListScope), draft, add, separator }

  private static let dragType = NSPasteboard.PasteboardType("io.github.woodpeckeer.hikidashi.group")

  var onDraggingChange: (Bool) -> Void = { _ in }

  let table = FocusableTableView()
  private let model: MainModel
  private var isSyncing = false
  private(set) weak var editingField: NSTextField?

  init(model: MainModel) {
    self.model = model
    super.init(frame: .zero)
    documentView = table
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true

    table.addTableColumn(NSTableColumn(identifier: .init("group")))
    table.headerView = nil
    table.rowHeight = 28
    table.style = .sourceList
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
    EmphasizedRowView(isStrong: model.focus == .groups)
  }

  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
    if case .scope = entries[row] { true } else { false }
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let entry = entries[row]
    switch entry {
    case .separator:
      let line = NSBox()
      line.boxType = .separator
      return line
    case .draft: return cell(title: "", icon: MainModel.defaultGroupIcon, isEditing: true)
    case .add:
      let cell = cell(title: L10n.text("group.add"), icon: "plus", isEditing: false)
      cell.textField?.textColor = .secondaryLabelColor
      addShortcut("⇧⌘N", to: cell)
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

  private func cell(title: String, icon: String, isEditing: Bool) -> NSTableCellView {
    let cell = NSTableCellView()
    let image = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil) ?? NSImage())
    let label = isEditing ? NSTextField(string: model.draftName) : NSTextField(labelWithString: title)
    label.lineBreakMode = .byTruncatingTail
    label.cell?.usesSingleLineMode = true
    if isEditing {
      label.placeholderString = L10n.text("group.new.name")
      label.cell?.isScrollable = true
      label.delegate = self
      editingField = label
    }
    cell.imageView = image
    cell.textField = label
    for view in [image, label] {
      view.translatesAutoresizingMaskIntoConstraints = false
      cell.addSubview(view)
    }
    NSLayoutConstraint.activate([
      image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
      image.widthAnchor.constraint(equalToConstant: 18),
      image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
      label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    return cell
  }

  private func addShortcut(_ shortcut: String, to cell: NSTableCellView) {
    let label = NSTextField(labelWithString: shortcut)
    label.font = .systemFont(ofSize: 11)
    label.textColor = .secondaryLabelColor
    label.translatesAutoresizingMaskIntoConstraints = false
    cell.addSubview(label)
    NSLayoutConstraint.activate([
      label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
      label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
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
