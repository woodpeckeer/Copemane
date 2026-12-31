import AppKit

extension NSStatusBarButton {
  /// 履歴の記録を一時停止しているかと、自動バックアップに失敗しているかの表示
  func show(isPaused: Bool, backupFailed: Bool = false) {
    // 外部アプリ向けの識別名
    setAccessibilityIdentifier("Copemane.StatusItem")
    let state = isPaused ? L10n.text("history.paused") : L10n.text("app.name")
    let failure = backupFailed ? [L10n.text("status.backupFailed")] : []
    image = .menuBarIcon(description: ([state] + failure).joined(separator: L10n.text("status.separator")), hasBadge: backupFailed)
    appearsDisabled = isPaused
    toolTip = ([state] + failure).joined(separator: "\n")
  }
}

extension NSImage {
  fileprivate static func menuBarIcon(description: String, hasBadge: Bool) -> NSImage? {
    var image = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    if hasBadge { image = image?.withWarningBadge() }
    image?.isTemplate = true
    image?.accessibilityDescription = description
    return image
  }

  /// 自動バックアップの失敗の印。右下に、丸で囲んだ「!」を重ねる。
  private func withWarningBadge() -> NSImage {
    NSImage(size: size, flipped: true) { rect in
      let context = NSGraphicsContext.current
      // 透明にする範囲を絵の中だけにし、背景のメニューバーを消さない。
      context?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
      defer { context?.cgContext.endTransparencyLayer() }
      self.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
      func circle(x: CGFloat, y: CGFloat, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
      }
      NSColor.black.setFill()
      // 元の絵と丸の間に、透明な隙間を作る。
      context?.compositingOperation = .clear
      circle(x: 14, y: 14, radius: 5).fill()
      context?.compositingOperation = .sourceOver
      circle(x: 14, y: 14, radius: 4).fill()
      // 丸の中の「!」を透明にする。
      context?.compositingOperation = .clear
      NSBezierPath(rect: NSRect(x: 13.25, y: 11.25, width: 1.5, height: 3.25)).fill()
      circle(x: 14, y: 16.1, radius: 0.9).fill()
      return true
    }
  }
}
