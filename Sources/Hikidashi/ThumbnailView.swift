import AppKit
import HikidashiCore

/// 一覧の行に出す、縁の付いた小さな画像。
final class ThumbnailView: NSView {
  static let size = NSSize(width: 64, height: 38)
  /// 細長い画像も見えるようにする、短い辺の長さ
  private static let shortestSide: CGFloat = 8
  private static let checkSize: CGFloat = 5

  private(set) var image: NSImage?
  private var pixelSize = NSSize.zero
  var isEmphasized = false {
    didSet { if isEmphasized != oldValue { needsDisplay = true } }
  }

  func show(_ image: NSImage?, of original: ItemImage?) {
    self.image = image
    pixelSize = original.map { NSSize(width: $0.width, height: $0.height) } ?? .zero
    isHidden = original == nil
    needsDisplay = true
  }

  /// 画像を置く位置。短い辺は 8 以上にする。
  static func frame(for pixels: NSSize, in bounds: NSRect) -> NSRect {
    guard pixels.width > 0, pixels.height > 0 else { return .zero }
    let scale = min(bounds.width / pixels.width, bounds.height / pixels.height, 1)
    let width = min(max(pixels.width * scale, shortestSide), bounds.width).rounded()
    let height = min(max(pixels.height * scale, shortestSide), bounds.height).rounded()
    return NSRect(x: (bounds.midX - width / 2).rounded(), y: (bounds.midY - height / 2).rounded(), width: width, height: height)
  }

  override func draw(_ dirtyRect: NSRect) {
    let frame = Self.frame(for: pixelSize, in: bounds)
    guard let image, !frame.isEmpty else { return }
    let radius = min(4, min(frame.width, frame.height) / 4)
    let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    drawChecks(in: frame)
    let scale = max(frame.width / image.size.width, frame.height / image.size.height)
    let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
    image.draw(in: NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height))
    NSGraphicsContext.restoreGraphicsState()

    (isEmphasized ? NSColor.alternateSelectedControlTextColor : .tertiaryLabelColor).setStroke()
    shape.stroke()
  }

  /// 画像の透明な部分の後ろに敷く市松模様
  private func drawChecks(in frame: NSRect) {
    NSColor.white.setFill()
    frame.fill()
    NSColor.lightGray.setFill()
    for row in 0...Int(frame.height / Self.checkSize) {
      for column in 0...Int(frame.width / Self.checkSize) where (row + column).isMultiple(of: 2) {
        NSRect(
          x: frame.minX + CGFloat(column) * Self.checkSize, y: frame.minY + CGFloat(row) * Self.checkSize,
          width: Self.checkSize, height: Self.checkSize
        ).fill()
      }
    }
  }
}
