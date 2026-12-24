import AppKit

extension NSStatusBarButton {
  /// 記録中か一時停止中かを、アイコンに表す。
  func show(isPaused: Bool) {
    // メニューバー管理アプリは、識別名が無いと変化する説明文でアイコンを見分ける。
    setAccessibilityIdentifier("Hikidashi.StatusItem")
    let description = isPaused ? L10n.text("history.paused") : L10n.text("app.name")
    image = NSImage(systemSymbolName: "tray.2", accessibilityDescription: description)
    appearsDisabled = isPaused
    toolTip = description
  }
}
