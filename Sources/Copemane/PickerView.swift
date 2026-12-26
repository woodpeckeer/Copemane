import AppKit

/// 窓の上に重ねて出す、絞り込める一覧。
@MainActor
final class PickerView: NSVisualEffectView, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
  static let width: CGFloat = 320
  /// 操作 11 件が収まる高さ
  private static let maximumHeight: CGFloat = 362

  var onDismiss: () -> Void = {}

  private let field = NSSearchField()
  private let table = NSTableView()
  private var list = PickerState(entries: [])

  private let palette: Palette?

  init(palette: Palette?) {
    self.palette = palette
    super.init(frame: .zero)
    material = .menu
    list = PickerState(entries: [])
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.borderWidth = 1
    layer?.masksToBounds = true

    field.delegate = self
    table.addTableColumn(NSTableColumn(identifier: .init("entry")))
    table.headerView = nil
    table.rowHeight = 26
    table.backgroundColor = .clear
    if palette != nil { table.selectionHighlightStyle = .none }
    table.refusesFirstResponder = true
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(clickRow)
    let scroll = NSScrollView()
    scroll.documentView = table
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true

    var fieldView: NSView = field
    if let palette {
      let background = ColorView(palette.pickerBackground)
      background.autoresizingMask = [.width, .height]
      addSubview(background)
      fieldView = FieldFrame(field, palette: palette)
    }
    for view in [fieldView, scroll] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    NSLayoutConstraint.activate([
      fieldView.topAnchor.constraint(equalTo: topAnchor, constant: 10),
      fieldView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      fieldView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      scroll.topAnchor.constraint(equalTo: fieldView.bottomAnchor, constant: 8),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
      scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
    ])
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override func updateLayer() {
    super.updateLayer()
    layer?.borderColor = (palette?.pickerBorder ?? .separatorColor).cgColor
  }

  /// 開いたときの件数に合わせた高さ。
  private(set) var preferredHeight = PickerView.maximumHeight

  func show(_ entries: [PickerEntry], placeholder: String?) {
    field.setPlaceholder(placeholder ?? L10n.text("picker.filter"), palette: palette)
    list = PickerState(entries: entries)
    if let current = entries.firstIndex(where: \.isCurrent) { list.select(current) }
    let rowHeight = table.rowHeight + table.intercellSpacing.height
    preferredHeight = min(Self.maximumHeight, 76 + CGFloat(max(entries.count, 1)) * rowHeight)
    field.stringValue = ""
    isHidden = false
    refresh()
    window?.makeFirstResponder(field)
  }

  func handle(_ event: NSEvent) -> Bool {
    if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
    switch event.keyCode {
    case 125: list.move(by: 1)
    case 126: list.move(by: -1)
    case 36, 76: runSelected()
    case 53: onDismiss()
    case 48: break
    default: return false
    }
    if !isHidden { syncSelection() }
    return true
  }

  private func runSelected() {
    onDismiss()
    list.runSelected()
  }

  @objc private func clickRow() {
    guard table.clickedRow >= 0 else { return }
    list.select(table.clickedRow)
    runSelected()
  }

  private func refresh() {
    table.reloadData()
    syncSelection()
  }

  private func syncSelection() {
    guard list.visible.indices.contains(list.selectedIndex) else { return }
    table.selectRowIndexes([list.selectedIndex], byExtendingSelection: false)
    table.scrollRowToVisible(list.selectedIndex)
  }

  func controlTextDidChange(_ notification: Notification) {
    list.filter = field.stringValue
    refresh()
  }

  func numberOfRows(in tableView: NSTableView) -> Int { list.visible.count }

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { EmphasizedRowView(isStrong: true, colors: palette?.items) }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let entry = list.visible[row]
    let cell = PickerCell(colors: palette?.items)
    let title = NSTextField(labelWithString: entry.title)
    title.lineBreakMode = .byTruncatingTail
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let shortcut = NSTextField(labelWithString: entry.shortcut ?? "")
    shortcut.textColor = .secondaryLabelColor
    cell.title = title
    cell.shortcut = shortcut
    var views: [NSView] = [title, NSView(), shortcut]
    if let icon = entry.icon, let image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) {
      let iconView = NSImageView(image: image)
      iconView.widthAnchor.constraint(equalToConstant: 18).isActive = true
      views.insert(iconView, at: 0)
    }
    let mark = entry.isCurrent ? ("checkmark", "picker.current") : entry.isPartlyCurrent ? ("minus", "picker.partlyCurrent") : nil
    if let (symbol, label) = mark, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: L10n.text(label)) {
      views.append(NSImageView(image: image))
    }
    cell.icons = views.compactMap { $0 as? NSImageView }
    cell.show(.none)
    let stack = NSStackView(views: views)
    stack.translatesAutoresizingMaskIntoConstraints = false
    cell.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
      stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
      stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
    ])
    return cell
  }
}

/// 操作 1 つ分の行。
private final class PickerCell: NSTableCellView, SelectionColoring {
  var title, shortcut: NSTextField?
  var icons: [NSImageView] = []
  private let colors: Palette.Rows?

  init(colors: Palette.Rows?) {
    self.colors = colors
    super.init(frame: .zero)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func show(_ selection: RowSelection) {
    guard let colors else { return }
    title?.textColor = colors.text(selection)
    shortcut?.textColor = colors.secondaryText(selection)
    for icon in icons { icon.contentTintColor = colors.icon(selection) }
  }
}

extension NSColor {
  /// 薄い背景でも見える枠の色
  static let cursorFrame = NSColor(name: nil) { $0.isDark ? .controlAccentColor : .selectedContentBackgroundColor }
  static let heading = NSColor(name: nil) { $0.isDark ? .secondaryLabelColor : NSColor(white: 0.4, alpha: 1) }
}
