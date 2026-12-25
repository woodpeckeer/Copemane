import AppKit

extension NSStatusBarButton {
  /// 記録中・一時停止中の表示
  func show(isPaused: Bool) {
    // メニューバー管理アプリがアイコンを見分ける名前
    setAccessibilityIdentifier("Copemane.StatusItem")
    let description = isPaused ? L10n.text("history.paused") : L10n.text("app.name")
    image = .menuBarIcon(description: description)
    appearsDisabled = isPaused
    toolTip = description
  }
}

extension NSImage {
  fileprivate static func menuBarIcon(description: String) -> NSImage? {
    let image = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    image?.isTemplate = true
    image?.accessibilityDescription = description
    return image
  }
}
