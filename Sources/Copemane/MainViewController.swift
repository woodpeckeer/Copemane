import AppKit
import CopemaneCore

/// 窓の中身。部品を並べ、キーをモデルに渡し、状態の変化を画面に反映する。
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
  let settingsButton: SettingsButton
  var isDragging = false

  private let sortButton = NSPopUpButton()
  private let statusIcon = NSImageView()
  let statusLabel = NSTextField(labelWithString: "")
  private let noticeIcon = NSImageView()
  private let noticeLabel = NSTextField(labelWithString: "")
  private let palette: Palette?
  private let picker: PickerView
  private let pickerShadow = NSView()
  private lazy var pickerHeight = pickerShadow.heightAnchor.constraint(equalToConstant: 0)

  init(model: MainModel, palette: Palette?) {
    self.model = model
    self.palette = palette
    items = ItemTableView(model: model, palette: palette)
    groupList = GroupListView(model: model, palette: palette)
    emptyView = EmptyStateView(model: model, palette: palette)
    settingsButton = SettingsButton(palette: palette) { [weak model] in model?.perform(.openSettings) }
    picker = PickerView(palette: palette)
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  // MARK: - 組み立て

  override func loadView() {
    let root = background(.windowBackground, palette?.windowBackground)
    root.setFrameSize(PanelController.defaultSize)
    view = root

    searchField.placeholderString = L10n.text("search.placeholder")
    searchField.delegate = self
    searchField.onFocus = { [weak self] in self?.searchFieldDidFocus() }
    sortButton.refusesFirstResponder = true
    sortButton.target = self
    sortButton.action = #selector(chooseSort)
    sortButton.toolTip = L10n.text("action.cycleSort") + " ⇧⌘S"
    sortButton.setContentHuggingPriority(.required, for: .horizontal)
    let header = NSStackView(views: [palette.map { FieldFrame(searchField, palette: $0) } ?? searchField, sortButton])

    let sidebar = background(.sidebar, palette?.sidebarBackground)
    let settingsLine = palette.map { ColorView($0.sidebar.weakBackground, height: 1) } ?? separatorLine(nil)
    for part in [groupList, settingsLine, settingsButton] {
      part.translatesAutoresizingMaskIntoConstraints = false
      sidebar.addSubview(part)
    }

    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    noticeIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
    noticeIcon.contentTintColor = palette?.warning ?? .systemOrange
    noticeLabel.font = .systemFont(ofSize: 11)
    if let palette { noticeLabel.textColor = palette.items.text }
    noticeLabel.lineBreakMode = .byTruncatingTail
    noticeLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
    let addButton = ActionButton(title: L10n.text("item.add")) { [weak model] in model?.perform(.newItem) }
    addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    addButton.imagePosition = .imageLeading
    addButton.controlSize = .small
    let addTitle = NSMutableAttributedString(string: addButton.title)
    addTitle.append(NSAttributedString(string: " ⌘N", attributes: [.foregroundColor: secondaryText]))
    addButton.attributedTitle = addTitle
    addButton.cell?.setAccessibilityLabel(L10n.text("action.newItem"))
    addButton.toolTip = L10n.text("action.newItem")
    let footer = NSStackView(views: [statusIcon, statusLabel, NSView(), noticeIcon, noticeLabel, addButton])

    let lines = [separatorLine(palette), separatorLine(palette)]
    for part in [header, lines[0], sidebar, items, lines[1], footer, emptyView, pickerShadow] {
      part.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(part)
    }
    picker.isHidden = true
    // 低い窓で縮む高さ
    pickerHeight.priority = .defaultLow
    pickerShadow.isHidden = true
    pickerShadow.wantsLayer = true
    pickerShadow.shadow = Self.makeShadow()
    pin(picker, to: pickerShadow)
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
      groupList.topAnchor.constraint(equalTo: sidebar.topAnchor),
      groupList.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
      groupList.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
      groupList.bottomAnchor.constraint(equalTo: settingsLine.topAnchor),
      settingsLine.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 16),
      settingsLine.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -16),
      settingsLine.heightAnchor.constraint(equalToConstant: 1),
      settingsLine.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -6),
      settingsButton.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 10),
      settingsButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -10),
      settingsButton.heightAnchor.constraint(equalToConstant: 28),
      settingsButton.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -8),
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
      pickerShadow.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      pickerShadow.topAnchor.constraint(equalTo: root.topAnchor, constant: 50),
      pickerShadow.widthAnchor.constraint(equalToConstant: PickerView.width),
      pickerShadow.bottomAnchor.constraint(lessThanOrEqualTo: lines[1].topAnchor, constant: -4),
      pickerHeight,
    ])
    connect()
  }

  private var secondaryText: NSColor { palette?.items.secondaryText ?? .secondaryLabelColor }
  private var errorColor: NSColor { palette?.error ?? .systemRed }

  private func background(_ material: NSVisualEffectView.Material, _ color: NSColor?) -> NSView {
    if let color { return ColorView(color) }
    let view = NSVisualEffectView()
    view.material = material
    return view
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

  private static func makeShadow() -> NSShadow {
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    return shadow
  }

  private func connect() {
    model.readDraft = { [weak self] in
      self?.items.readDraft()
      self?.groupList.readDraft()
    }
    model.onReload = { [weak self] in self?.refresh() }
    model.onSelectionChange = { [weak self] in self?.selectionDidChange() }
    model.onEditingChange = { [weak self] in self?.editingDidChange() }
    model.onStatusChange = { [weak self] in
      guard let self else { return }
      refreshFooter()
      if let status = model.status { announce(status.text) }
    }
    model.onFocusChange = { [weak self] in self?.focusDidChange() }
    model.onShowPicker = { [weak self] in self?.openPicker($0, placeholder: $1) }
    model.firstVisibleRow = { [weak items] in items?.firstVisibleItem ?? 0 }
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
    let isError = status?.isError == true
    statusLabel.textColor = isError ? errorColor : secondaryText
    if let status {
      statusLabel.stringValue = status.text
    } else {
      statusLabel.attributedStringValue = styled(hint)
    }
    statusIcon.isHidden = !isError
    statusIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
    statusIcon.contentTintColor = errorColor

    // 一覧が空のときは、同じ文が中央に出ている。
    let notice = model.rows.isEmpty && model.query.isEmpty ? nil : model.recordingNotice
    noticeLabel.stringValue = notice ?? ""
    noticeLabel.toolTip = notice
    noticeLabel.isHidden = notice == nil
    noticeIcon.isHidden = notice == nil
  }

  /// 「キー 説明」の組を全角の空白で並べた文の、キーだけを濃くする。
  private func styled(_ hint: String) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for part in hint.split(separator: "　") {
      let words = part.split(separator: " ", maxSplits: 1).map(String.init)
      if result.length > 0 { result.append(NSAttributedString(string: "　")) }
      result.append(NSAttributedString(string: words[0], attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: palette?.items.text ?? .labelColor]))
      if words.count > 1 {
        result.append(NSAttributedString(string: " " + words[1], attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: secondaryText]))
      }
    }
    return result
  }

  private var hint: String {
    if isPickerOpen { return L10n.text("hint.picker") }
    switch model.editing {
    case .item: return L10n.text(model.editingImageRow == nil ? "hint.editing" : "hint.editingName")
    case .group: return L10n.text("hint.editingName")
    case nil: break
    }
    if model.focus == .groups, model.selectedGroup != nil { return L10n.text("hint.group") }
    if model.hasMultipleSelection { return L10n.text(model.scope == .history ? "hint.manyHistory" : "hint.many", model.selectedIDs.count) }
    return model.scope == .history ? L10n.text("hint.history") : L10n.text("hint.item")
  }

  /// 最後に読み上げた行のグループ。
  private var spokenGroupID: Int64?

  private func selectionDidChange() {
    items.syncSelection()
    refreshFooter()
    // キー入力の対象は検索欄なので、選んだ行は読み上げ機能に通知する。
    guard let row = model.rows.first(where: { $0.id == model.cursorID }) else { return }
    var parts = [model.spokenLabel(for: row)]
    if model.scope == .all, row.groupID != spokenGroupID { parts.insert(model.name(of: .group(row.groupID)), at: 0) }
    spokenGroupID = row.groupID
    if model.hasMultipleSelection || row.id != model.selectedID {
      parts += [L10n.text(model.selectedIDs.contains(row.id) ? "item.selected" : "item.notSelected"), L10n.text("item.manySelected", model.selectedIDs.count)]
    }
    announce(parts.joined(separator: ", "))
  }

  lazy var announce: (String) -> Void = { [weak self] in self?.postAnnouncement($0) }

  private func postAnnouncement(_ text: String) {
    guard let window = view.window, window.isKeyWindow else { return }
    NSAccessibility.post(
      element: window, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
    )
  }

  private func editingDidChange() {
    emptyView.refresh()
    refreshFooter()
    // 名前と検索の欄は取り消しの記録を共有するため、欄を移るたびに消す。
    view.window?.undoManager?.removeAllActions()
    groupList.syncEditing()
    items.syncEditing()
    if model.editing == nil { moveFirstResponder() }
  }

  // MARK: - キー入力の対象

  private func focusDidChange() {
    groupList.reload()
    items.reload()
    refreshFooter()
    if model.editing == nil { moveFirstResponder() }
  }

  func moveFirstResponder() {
    switch model.focus {
    case .search:
      guard searchField.currentEditor() == nil else { return }
      view.window?.makeFirstResponder(searchField)
      // 続きを打てるよう、文字を選択せず、カーソルを末尾に置く。
      searchField.currentEditor()?.selectedRange = NSRange(location: (searchField.stringValue as NSString).length, length: 0)
    case .items: items.table.takeFocus()
    case .groups: groupList.table.takeFocus()
    }
  }

  /// 検索欄をクリックしたときは、編集を保存してから検索に移る。
  private func searchFieldDidFocus() {
    guard model.editing != nil || model.focus != .search else { return }
    DispatchQueue.main.async { [model] in
      // 保存できなかったときは、編集の欄に戻る。
      guard model.finishEditing() else { return model.onEditingChange() }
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

  private func openPicker(_ entries: [PickerEntry], placeholder: String?) {
    pickerShadow.isHidden = false
    picker.show(entries, placeholder: placeholder)
    pickerHeight.constant = picker.preferredHeight
    items.isCovered = true
    refreshFooter()
  }

  /// 上に重ねた一覧の外が押されたら、重ねた一覧だけを閉じる。閉じたら true を返す。
  func closePicker(forClickAt point: NSPoint) -> Bool {
    guard isPickerOpen, !pickerShadow.frame.contains(view.convert(point, from: nil)) else { return false }
    closePicker()
    return true
  }

  func closePicker() {
    guard isPickerOpen else { return }
    picker.isHidden = true
    pickerShadow.isHidden = true
    items.isCovered = false
    refreshFooter()
    moveFirstResponder()
  }

  /// 処理したら true を返す。false なら、キーは入力欄に届く。
  func handle(_ event: NSEvent) -> Bool {
    if isPickerOpen, windowCommand(event) == nil { return picker.handle(event) }
    let context = KeyContext(
      isComposing: (view.window?.firstResponder as? NSTextView)?.hasMarkedText() ?? false,
      isEditing: model.editing != nil,
      queryIsEmpty: model.query.isEmpty,
      focus: model.focus,
      undoesItemsFirst: model.undoesItemsFirst,
      hasMultipleSelection: model.hasMultipleSelection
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
    // 編集を終えるとメニューの選択が今の並び順に戻るため、先に読む。
    let mode = Self.sortModes[sortButton.indexOfSelectedItem].0
    guard model.finishEditing() else { return refreshSort() }
    model.setSortMode(mode)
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
