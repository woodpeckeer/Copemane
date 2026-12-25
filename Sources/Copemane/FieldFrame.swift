import AppKit

/// 標準の枠を外した入力欄を中に置く、配色した枠。
final class FieldFrame: NSView {
  private let field: NSTextField
  private let palette: Palette
  private let radius: CGFloat?
  private let height: CGFloat
  private var focusObservation: NSKeyValueObservation?

  /// radius が nil なら、左右の端を半円にする。
  init(_ field: NSTextField, palette: Palette, radius: CGFloat? = nil) {
    self.field = field
    self.palette = palette
    self.radius = radius
    height = field.intrinsicContentSize.height
    super.init(frame: .zero)
    let cell = field is NSSearchField ? PlainSearchFieldCell(textCell: field.stringValue) : PlainFieldCell(textCell: field.stringValue)
    cell.isEditable = true
    cell.isScrollable = true
    cell.usesSingleLineMode = true
    cell.lineBreakMode = field.lineBreakMode
    cell.font = field.font
    let placeholder = field.placeholderString ?? ""
    field.cell = cell
    field.setPlaceholder(placeholder, palette: palette)
    if let search = cell as? NSSearchFieldCell {
      search.searchButtonCell?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(paletteColors: [palette.items.secondaryText]))
    }
    // false だと、入力中の文字が虫眼鏡に重なる。
    field.isBordered = true
    field.drawsBackground = false
    field.focusRingType = .none
    field.textColor = palette.items.text
    field.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    let inset: CGFloat = field is NSSearchField ? 0 : 3
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
      field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }

  var isFocused: Bool { field.currentEditor() != nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    focusObservation = window?.observe(\.firstResponder) { [weak self] _, _ in
      MainActor.assumeIsolated { self?.needsDisplay = true }
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    let width: CGFloat = isFocused ? 3 : 1
    let radius = radius ?? bounds.height / 2
    let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: radius - width / 2, yRadius: radius - width / 2)
    palette.fieldBackground.setFill()
    shape.fill()
    (isFocused ? palette.focusRing : palette.fieldBorder).setStroke()
    shape.lineWidth = width
    shape.stroke()
  }
}

/// 枠の線を描かない欄のセル
private final class PlainFieldCell: NSTextFieldCell {
  override func draw(withFrame cellFrame: NSRect, in controlView: NSView) { drawInterior(withFrame: cellFrame, in: controlView) }
}

/// 枠の線を描かない検索欄のセル
private final class PlainSearchFieldCell: NSSearchFieldCell {
  override func draw(withFrame cellFrame: NSRect, in controlView: NSView) { drawInterior(withFrame: cellFrame, in: controlView) }
}

extension NSTextField {
  func setPlaceholder(_ text: String, palette: Palette?) {
    placeholderString = text
    guard let palette, let font else { return }
    placeholderAttributedString = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: palette.items.secondaryText])
  }
}
