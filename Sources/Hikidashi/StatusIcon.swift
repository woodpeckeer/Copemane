import AppKit

/// メニューバーの印。アプリのアイコンと同じ、見出し札の入った引き出しの形。
enum StatusIcon {
  static func image(description: String) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setStroke()
      for path in [drawer, handle, card] {
        path.lineWidth = 1.3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
      }
      return true
    }
    // メニューバーの明るさに合わせて、macOS に色を塗らせる。
    image.isTemplate = true
    image.accessibilityDescription = description
    return image
  }

  private static var drawer: NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: 1.65, y: 2.15, width: 14.7, height: 7.7), xRadius: 1.8, yRadius: 1.8)
  }

  private static var handle: NSBezierPath { line([(7, 6), (11, 6)]) }

  private static var card: NSBezierPath {
    line([(3.4, 9.8), (3.4, 15.6), (8, 15.6), (9.2, 13.4), (14.6, 13.4), (14.6, 9.8)])
  }

  private static func line(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: points[0].0, y: points[0].1))
    for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1)) }
    return path
  }
}
