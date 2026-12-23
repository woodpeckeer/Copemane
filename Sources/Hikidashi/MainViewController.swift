import AppKit
import HikidashiCore

/// 窓の中身。部品を並べ、キーと状態の変化をつなぐ。
@MainActor
final class MainViewController: NSViewController, NSSearchFieldDelegate {
  private static let sidebarWidth: CGFloat = 180
  private static let sortModes: [(SortMode, String)] = [
    (.manual, L10n.text("sort.manual")), (.name, L10n.text("sort.name")), (.mostUsed, L10n.text("sort.mostUsed")),
  ]

  let model: MainModel
  let searchField = SearchField()
  let items: ItemTableView
  let groupList: GroupListView
  let emptyView: EmptyStateView
  var isDragging = false

  private let sortButton = NSPopUpButton()
  private let statusIcon = NSImageView()
  private let statusLabel = NSTextField(labelWithString: "")
  private let picker = PickerView()

  init(model: MainModel) {
    self.model = model
    items = ItemTableView(model: model)
    groupList = GroupListView(model: model)
    emptyView = EmptyStateView(model: model)
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  // MARK: - 組み立て

  override func loadView() {
    let root = NSVisualEffectView()
    root.material = .windowBackground
    root.setFrameSize(PanelController.defaultSize)
    view = root

    searchField.placeholderString = L10n.text("search.placeholder")
    searchField.delegate = self
    searchField.onFocus = { [weak self] in self?.searchFieldDidFocus() }
    sortButton.refusesFirstResponder = true
    sortButton.target = self
    sortButton.action = #selector(chooseSort)
    sortButton.setContentHuggingPriority(.required, for: .horizontal)
    let header = NSStackView(views: [searchField, sortButton])

    let sidebar = NSVisualEffectView()
    sidebar.material = .sidebar
    pin(groupList, to: sidebar)

    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let addButton = ActionButton(title: L10n.text("item.add")) { [weak model] in model?.perform(.newItem) }
    addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    addButton.imagePosition = .imageLeading
    addButton.controlSize = .small
    let footer = NSStackView(views: [statusIcon, statusLabel, NSView(), addButton])

    let lines = [NSBox(), NSBox()]
    lines.forEach { $0.boxType = .separator }
    for part in [header, lines[0], sidebar, items, lines[1], footer, emptyView, picker] {
      part.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(part)
    }
    picker.isHidden = true
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
      header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
      header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
      lines[0].topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
      lines[0].leadingAnchor.constraint(equalTo: root.leadingAnchor),
      lines[0].trailingAnchor.constraint(equalTo: root.trailingAnchor),
      sidebar.topAnchor.constraint(equalTo: lines[0].bottomAnchor),
      sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      sidebar.widthAnchor.constraint(equalToConstant: Self.sidebarWidth),
      sidebar.bottomAnchor.constraint(equalTo: lines[1].topAnchor),
      items.topAnchor.constraint(equalTo: sidebar.topAnchor),
      items.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
      items.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      items.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
      lines[1].leadingAnchor.constraint(equalTo: root.leadingAnchor),
      lines[1].trailingAnchor.constraint(equalTo: root.trailingAnchor),
      lines[1].bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -6),
      footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
      footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
      footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
      footer.heightAnchor.constraint(equalToConstant: 22),
      emptyView.centerXAnchor.constraint(equalTo: items.centerXAnchor),
      emptyView.centerYAnchor.constraint(equalTo: items.centerYAnchor),
      picker.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      picker.topAnchor.constraint(equalTo: root.topAnchor, constant: 50),
      picker.widthAnchor.constraint(equalToConstant: PickerView.size.width),
      picker.heightAnchor.constraint(equalToConstant: PickerView.size.height),
    ])
    connect()
  }

  private func pin(_ child: NSView, to parent: NSView) {
    child.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(child)
    NSLayoutConstraint.activate([
      child.topAnchor.constraint(equalTo: parent.topAnchor),
      child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
      child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
      child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
    ])
  }

  private func connect() {
    model.onReload = { [weak self] in self?.refresh() }
    model.onSelectionChange = { [weak self] in self?.selectionDidChange() }
    model.onEditingChange = { [weak self] in self?.editingDidChange() }
    model.onStatusChange = { [weak self] in self?.refreshFooter() }
    model.onFocusChange = { [weak self] in self?.focusDidChange() }
    model.onShowPicker = { [weak self] in self?.picker.show($0) }
    model.firstVisibleRow = { [weak items] in items?.firstVisibleRow ?? 0 }
    picker.onDismiss = { [weak self] in self?.closePicker() }
    items.onDraggingChange = { [weak self] in self?.isDragging = $0 }
    groupList.onDraggingChange = { [weak self] in self?.isDragging = $0 }
  }

  // MARK: - 画面の更新

  private func refresh() {
    if searchField.stringValue != model.query { searchField.stringValue = model.query }
    groupList.reload()
    items.reload()
    emptyView.refresh()
    refreshSort()
    refreshFooter()
  }

  private func refreshSort() {
    sortButton.removeAllItems()
    if model.scope == .history {
      sortButton.addItem(withTitle: L10n.text("sort.newest"))
      sortButton.isEnabled = false
    } else {
      sortButton.addItems(withTitles: Self.sortModes.map(\.1))
      sortButton.selectItem(at: Self.sortModes.firstIndex { $0.0 == model.sortMode } ?? 0)
      sortButton.isEnabled = true
    }
  }

  private func refreshFooter() {
    let status = model.status
    let warning = status == nil ? model.recordingNotice : nil
    statusLabel.stringValue = status?.text ?? warning ?? hint
    statusLabel.toolTip = statusLabel.stringValue
    statusLabel.textColor = status?.isError == true ? .systemRed : .secondaryLabelColor
    let showsIcon = status?.isError == true || warning != nil
    statusIcon.isHidden = !showsIcon
    statusIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
    statusIcon.contentTintColor = status?.isError == true ? .systemRed : .systemOrange
    if let status { announce(status.text) }
  }

  private var hint: String {
    switch model.editing {
    case .item: return L10n.text("hint.editing")
    case .group: return L10n.text("hint.editingGroup")
    case nil: break
    }
    if model.focus == .groups, model.selectedGroup != nil { return L10n.text("hint.group") }
    return model.scope == .history ? L10n.text("hint.history") : L10n.text("hint.item")
  }

  private func selectionDidChange() {
    items.syncSelection()
    // 入力の位置は検索欄のままなので、選んだ行は自分で読み上げに知らせる。
    if let row = model.selectedRow { announce(model.spokenLabel(for: row)) }
  }

  private func announce(_ text: String) {
    guard let window = view.window, window.isKeyWindow else { return }
    NSAccessibility.post(
      element: window, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
    )
  }

  private func editingDidChange() {
    emptyView.refresh()
    refreshFooter()
    if model.editing == nil {
      moveFirstResponder()
    } else {
      groupList.syncEditing()
      items.syncEditing()
    }
  }

  // MARK: - 入力の位置

  private func focusDidChange() {
    groupList.reload()
    items.reload()
    refreshFooter()
    if model.editing == nil { moveFirstResponder() }
  }

  func moveFirstResponder() {
    switch model.focus {
    case .search: if searchField.currentEditor() == nil { view.window?.makeFirstResponder(searchField) }
    case .items: items.table.takeFocus()
    case .groups: groupList.table.takeFocus()
    }
  }

  /// 検索欄をクリックしたときは、編集を保存してから検索に移る。
  private func searchFieldDidFocus() {
    guard model.editing != nil || model.focus != .search else { return }
    DispatchQueue.main.async { [model] in
      model.finishEditingBeforeClosing()
      model.focus = .search
    }
  }

  private func moveFocus(by offset: Int) {
    let order = [Focus.search, .items, .groups]
    let index = order.firstIndex(of: model.focus) ?? 0
    model.focus = order[(index + offset + order.count) % order.count]
  }

  // MARK: - 操作

  var isPickerOpen: Bool { !picker.isHidden }

  func closePicker() {
    guard isPickerOpen else { return }
    picker.isHidden = true
    moveFirstResponder()
  }

  /// 処理したら true を返す。false なら、キーは入力欄に届く。
  func handle(_ event: NSEvent) -> Bool {
    if isPickerOpen { return picker.handle(event) }
    let context = KeyContext(
      isComposing: (view.window?.firstResponder as? NSTextView)?.hasMarkedText() ?? false,
      isEditing: model.editing != nil,
      queryIsEmpty: model.query.isEmpty,
      focus: model.focus
    )
    switch command(for: event, in: context) {
    case nil:
      if isTyping(event), model.editing == nil, model.focus != .search { model.focus = .search }
      return false
    case .focusNext: moveFocus(by: 1)
    case .focusPrevious: moveFocus(by: -1)
    case .insertNewline: items.insertNewline()
    case let command?: model.perform(command)
    }
    return true
  }

  private func isTyping(_ event: NSEvent) -> Bool {
    guard event.modifierFlags.isDisjoint(with: [.command, .control]), let first = event.characters?.unicodeScalars.first else { return false }
    let functionKeys = 0xF700...0xF8FF
    return first.value >= 0x20 && first.value != 0x7F && !functionKeys.contains(Int(first.value))
  }

  @objc private func chooseSort() {
    model.finishEditingBeforeClosing()
    model.setSortMode(Self.sortModes[sortButton.indexOfSelectedItem].0)
  }

  func controlTextDidChange(_ notification: Notification) {
    model.setQuery(searchField.stringValue)
  }
}

final class SearchField: NSSearchField {
  var onFocus: () -> Void = {}
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus() }
    return accepted
  }
}
