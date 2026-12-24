import AppKit

extension NSStatusBarButton {
  /// 記録中・一時停止中の表示
  func show(isPaused: Bool) {
    // メニューバー管理アプリが見分けるための固定の名前
    setAccessibilityIdentifier("Hikidashi.StatusItem")
    let description = isPaused ? L10n.text("history.paused") : L10n.text("app.name")
    image = .drawer(description: description)
    appearsDisabled = isPaused
    toolTip = description
  }
}

extension NSImage {
  /// アプリのアイコンを単色にした、メニューバー用の引き出し
  fileprivate static func drawer(description: String) -> NSImage {
    // 整数の座標にそろえ、1 倍の画面でのにじみを防ぐ。
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setFill()

      // 取っ手の形をくり抜いた前板
      let front = NSBezierPath(roundedRect: NSRect(x: 2, y: 3, width: 14, height: 7), xRadius: 2, yRadius: 2)
      front.appendRoundedRect(NSRect(x: 6, y: 6, width: 6, height: 2), xRadius: 1, yRadius: 1)
      front.windingRule = .evenOdd
      front.fill()

      // 上につまみの付いた札
      NSRect(x: 4, y: 11, width: 10, height: 2).fill()
      let tab = NSBezierPath()
      tab.move(to: NSPoint(x: 8, y: 13))
      tab.appendArc(from: NSPoint(x: 8, y: 15), to: NSPoint(x: 13, y: 15), radius: 1)
      tab.appendArc(from: NSPoint(x: 13, y: 15), to: NSPoint(x: 13, y: 13), radius: 1)
      tab.line(to: NSPoint(x: 13, y: 13))
      tab.fill()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = description
    return image
  }
}
