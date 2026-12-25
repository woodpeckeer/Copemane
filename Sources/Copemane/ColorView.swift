import AppKit

/// 1 色で塗る面。
final class ColorView: NSView {
  private let color: NSColor
  private let height: CGFloat

  init(_ color: NSColor, height: CGFloat = NSView.noIntrinsicMetric) {
    self.color = color
    self.height = height
    super.init(frame: .zero)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }

  override func draw(_ dirtyRect: NSRect) {
    color.setFill()
    bounds.fill()
  }
}

/// 区切り線
@MainActor
func separatorLine(_ palette: Palette?) -> NSView {
  if let palette { return ColorView(palette.separator, height: 1) }
  let line = NSBox()
  line.boxType = .separator
  return line
}
