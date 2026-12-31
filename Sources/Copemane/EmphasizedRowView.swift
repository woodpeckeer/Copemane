import AppKit

/// 一覧の行の選ばれ方
enum RowSelection { case none, weak, strong }

/// 行の選ばれ方に合わせて、文字とアイコンの色を変えるセル。
@MainActor
protocol SelectionColoring { func show(_ selection: RowSelection) }

/// 選択の色の濃さを isStrong で決める行。
final class EmphasizedRowView: NSTableRowView {
  private let isStrong: Bool
  var hasCursor = false {
    didSet { if hasCursor != oldValue { needsDisplay = true } }
  }

  private let colors: Palette.Rows?
  private let cursorColor: NSColor
  private let isInset: Bool

  /// nil の colors は標準の色
  init(isStrong: Bool, colors: Palette.Rows? = nil, cursorColor: NSColor? = nil, isInset: Bool = false) {
    self.isStrong = isStrong
    self.colors = colors
    self.cursorColor = cursorColor ?? .cursorFrame
    self.isInset = isInset
    super.init(frame: .zero)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override var isEmphasized: Bool {
    get { isStrong }
    set {}
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard hasCursor else { return }
    switch (selection, colors) {
    case (.none, _): cursorColor.setStroke()
    case (.weak, let colors?): colors.weakMark.setStroke()
    case (_, let colors): (colors?.strongText ?? .alternateSelectedControlTextColor).setStroke()
    }
    let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4)
    frame.lineWidth = 2
    frame.stroke()
  }

  private var selection: RowSelection { isSelected ? (isStrong ? .strong : .weak) : .none }

  override var isSelected: Bool {
    didSet {
      showSelection()
      // 標準の選択の色を使わない一覧では、選択が変わっても背景が描き直されない。
      needsDisplay = true
    }
  }

  override func didAddSubview(_ subview: NSView) {
    super.didAddSubview(subview)
    showSelection()
  }

  private func showSelection() {
    for case let cell as any SelectionColoring in subviews { cell.show(selection) }
  }

  private var selectionShape: NSBezierPath {
    isInset ? NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 8, yRadius: 8) : NSBezierPath(rect: bounds)
  }

  override func drawBackground(in dirtyRect: NSRect) {
    super.drawBackground(in: dirtyRect)
    guard let colors, isSelected else { return }
    (isStrong ? colors.strongBackground : colors.weakBackground).setFill()
    selectionShape.fill()
    guard !isStrong else { return }
    colors.weakMark.setFill()
    NSBezierPath(roundedRect: NSRect(x: isInset ? 11 : 1, y: 5, width: 3, height: bounds.height - 10), xRadius: 1.5, yRadius: 1.5).fill()
  }

  /// 項目を落とす先の印
  override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {
    guard let colors, isInset else { return super.drawDraggingDestinationFeedback(in: dirtyRect) }
    (isSelected ? colors.text(selection) : colors.icon).setStroke()
    let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 11, dy: 1), xRadius: 7, yRadius: 7)
    frame.lineWidth = 2
    frame.stroke()
  }
}
