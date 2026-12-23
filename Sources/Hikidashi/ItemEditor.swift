import AppKit

/// 一覧の行の中で、名前と中身を直す欄。
@MainActor
final class ItemEditor: NSView, NSTextFieldDelegate, NSTextViewDelegate {
  private static let lineHeight: CGFloat = 16
  private static let visibleLines = 3...8
  static let bodyFont = NSFont.systemFont(ofSize: 12)

  var onChange: (_ name: String, _ body: String) -> Void = { _, _ in }
  var onFocus: (MainModel.Field) -> Void = { _ in }
  var onHeightChange: () -> Void = {}

  private let nameField = FocusReportingField()
  private let bodyView = FocusReportingTextView(usingTextLayoutManager: true)
  private let scroll = NSScrollView()
  private(set) var height: CGFloat = 0

  init() {
    super.init(frame: .zero)
    nameField.placeholderString = L10n.text("item.name.placeholder")
    nameField.font = .systemFont(ofSize: 13, weight: .medium)
    nameField.delegate = self
    nameField.cell?.usesSingleLineMode = true
    nameField.cell?.isScrollable = true
    nameField.onFocus = { [weak self] in self?.onFocus(.name) }

    // コマンドなどをそのまま残すため、入力した文字を置き換える機能を切る。
    bodyView.isRichText = false
    bodyView.isAutomaticQuoteSubstitutionEnabled = false
    bodyView.isAutomaticDashSubstitutionEnabled = false
    bodyView.isAutomaticTextReplacementEnabled = false
    bodyView.isAutomaticSpellingCorrectionEnabled = false
    bodyView.allowsUndo = true
    bodyView.font = Self.bodyFont
    bodyView.textContainerInset = NSSize(width: 2, height: 4)
    bodyView.autoresizingMask = .width
    bodyView.isVerticallyResizable = true
    bodyView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    bodyView.delegate = self
    bodyView.setAccessibilityLabel(L10n.text("item.body.placeholder"))
    bodyView.onFocus = { [weak self] in self?.onFocus(.body) }
    scroll.documentView = bodyView
    scroll.hasVerticalScroller = true
    scroll.borderType = .lineBorder

    addSubview(nameField)
    addSubview(scroll)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func load(name: String, body: String) {
    nameField.stringValue = name
    bodyView.string = body
    bodyView.undoManager?.removeAllActions(withTarget: bodyView)
    height = Self.height(for: body)
  }

  func focus(_ field: MainModel.Field) {
    switch field {
    case .name: window?.makeFirstResponder(nameField)
    case .body: window?.makeFirstResponder(bodyView)
    }
  }

  func insertNewline() {
    guard window?.firstResponder === bodyView else { return }
    bodyView.insertNewlineIgnoringFieldEditor(nil)
  }

  override func layout() {
    super.layout()
    let nameWidth = ItemCell.nameWidth(in: bounds.width)
    nameField.frame = NSRect(x: ItemCell.leading, y: bounds.height - 5 - 24, width: nameWidth, height: 24)
    let bodyX = ItemCell.leading + nameWidth + 8
    scroll.frame = NSRect(x: bodyX, y: 5, width: bounds.width - bodyX - 8, height: bounds.height - 10)
  }

  func controlTextDidChange(_ notification: Notification) { reportChange() }

  func textDidChange(_ notification: Notification) {
    reportChange()
    let newHeight = Self.height(for: bodyView.string)
    guard newHeight != height else { return }
    height = newHeight
    onHeightChange()
  }

  private func reportChange() { onChange(nameField.stringValue, bodyView.string) }

  private static func height(for body: String) -> CGFloat {
    let lines = body.utf8.lazy.filter { $0 == UInt8(ascii: "\n") }.prefix(visibleLines.upperBound).count + 1
    return CGFloat(min(max(lines, visibleLines.lowerBound), visibleLines.upperBound)) * lineHeight + 22
  }
}

private final class FocusReportingField: NSTextField {
  var onFocus: () -> Void = {}
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus() }
    return accepted
  }
}

private final class FocusReportingTextView: NSTextView {
  var onFocus: () -> Void = {}
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus() }
    return accepted
  }
}
