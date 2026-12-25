import AppKit
import CopemaneCore

/// 一覧の行の中で、名前と中身を直す欄。
@MainActor
final class ItemEditor: NSView, NSTextFieldDelegate, NSTextViewDelegate {
  private static let textHeights: ClosedRange<CGFloat> = 48...128
  private static let margin: CGFloat = 8
  /// 文字の欄が、文字の左右に取る余白。
  private static let textPadding: CGFloat = 7
  static let bodyFont = NSFont.systemFont(ofSize: 12)

  var onFocus: (MainModel.Field) -> Void = { _ in }
  var onHeightChange: () -> Void = {}

  let nameField = FocusReportingField()
  let bodyView = FocusReportingTextView(usingTextLayoutManager: true)
  private let scroll: FocusRingScrollView
  private let nameFrame: NSView
  private let thumbnailView = ThumbnailView()
  private var isImage = false
  /// 名前の欄の左端。編集前の行の名前とそろえる。
  var leading = ItemCell.leading
  private var height: CGFloat = 0
  private let bodyUndo = UndoManager()

  init(palette: Palette?) {
    scroll = FocusRingScrollView(palette: palette)
    nameField.placeholderString = L10n.text("item.name.placeholder")
    nameField.font = .systemFont(ofSize: 13, weight: .medium)
    if let palette { nameFrame = FieldFrame(nameField, palette: palette, radius: 6) } else { nameFrame = nameField }
    super.init(frame: .zero)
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
    bodyView.onFocusChange = { [weak self] isFocused in
      self?.scroll.isFocused = isFocused
      if isFocused { self?.onFocus(.body) }
    }
    if let palette {
      bodyView.textColor = palette.items.text
      bodyView.backgroundColor = palette.fieldBackground
    }
    scroll.documentView = bodyView
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay

    addSubview(nameFrame)
    addSubview(scroll)
    addSubview(thumbnailView)
    thumbnailView.isHidden = true
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  /// 編集する項目の読み込み
  func load(name: String, body: String, image: ItemImage? = nil, thumbnail: NSImage? = nil) {
    isImage = image != nil
    thumbnailView.show(thumbnail, of: image)
    scroll.isHidden = isImage
    needsLayout = true
    nameField.stringValue = name
    bodyView.string = body
    bodyUndo.removeAllActions()
  }

  /// 前に直した項目の取り消しが混ざらないよう、中身の欄は専用の UndoManager を使う。
  func undoManager(for view: NSTextView) -> UndoManager? { bodyUndo }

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
    nameFrame.frame = NSRect(x: leading - 4, y: isImage ? ((bounds.height - 24) / 2).rounded() : bounds.height - Self.margin - 24, width: nameWidth + 4, height: 24)
    thumbnailView.frame = ItemCell.thumbnailFrame(x: leading + nameWidth + 10, in: bounds)
    let bodyX = bodyX(in: bounds.width)
    scroll.frame = NSRect(x: bodyX, y: Self.margin, width: bounds.width - bodyX - Self.margin, height: bounds.height - Self.margin * 2)
    updateHeight()
  }

  func textDidChange(_ notification: Notification) { updateHeight() }

  // MARK: - 高さ

  func height(in width: CGFloat) -> CGFloat {
    height = measuredHeight(in: width)
    return height
  }

  /// 配置の途中で行の高さを変えないよう、終わってから知らせる。
  private func updateHeight() {
    guard measuredHeight(in: bounds.width) != height else { return }
    DispatchQueue.main.async { [weak self] in self?.onHeightChange() }
  }

  private func measuredHeight(in width: CGFloat) -> CGFloat {
    if isImage { return ItemCell.imageHeight }
    // 高さは先頭の一部だけで測り、長い中身でも遅くしない。
    let visible = String(bodyView.string.prefix(3000))
    let textWidth = width - bodyX(in: width) - Self.margin - Self.textPadding * 2
    let size = (visible as NSString).boundingRect(
      with: NSSize(width: max(textWidth, 50), height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.bodyFont]
    ).size
    // 末尾の改行の後ろにも、入力する 1 行がある。
    let lastLine = visible.hasSuffix("\n") ? Self.bodyFont.boundingRectForFont.height : 0
    let text = min(max(size.height + lastLine, Self.textHeights.lowerBound), Self.textHeights.upperBound)
    return text.rounded(.up) + 8 + Self.margin * 2
  }

  private func bodyX(in width: CGFloat) -> CGFloat {
    leading + ItemCell.nameWidth(in: width) + 10 - Self.textPadding
  }
}

/// 中の文字の欄がキー入力の対象のとき、枠を強く出す。
private final class FocusRingScrollView: NSScrollView {
  var isFocused = false {
    didSet { updateBorder() }
  }

  private let focusedColor, borderColor: NSColor

  init(palette: Palette?) {
    focusedColor = palette?.focusRing ?? .keyboardFocusIndicatorColor
    borderColor = palette?.fieldBorder ?? .separatorColor
    super.init(frame: .zero)
    borderType = .noBorder
    wantsLayer = true
    layer?.cornerRadius = 6
    updateBorder()
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateBorder()
  }

  override func updateLayer() {
    super.updateLayer()
    // 描画のたびに macOS が枠を消すため、付け直す。
    updateBorder()
  }

  private func updateBorder() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.borderColor = (isFocused ? focusedColor : borderColor).cgColor
    }
    layer?.borderWidth = isFocused ? 3 : 1
  }
}

final class FocusReportingField: NSTextField {
  var onFocus: () -> Void = {}
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocus() }
    return accepted
  }
}

final class FocusReportingTextView: NSTextView {
  var onFocusChange: (Bool) -> Void = { _ in }
  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { onFocusChange(true) }
    return accepted
  }
  override func resignFirstResponder() -> Bool {
    let accepted = super.resignFirstResponder()
    if accepted { onFocusChange(false) }
    return accepted
  }
}
