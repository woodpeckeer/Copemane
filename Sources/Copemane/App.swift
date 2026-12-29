import AppKit

@main
@MainActor
struct Main {
  static func main() {
    let app = Application.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}

final class Application: NSApplication {
  /// 設定の画面へのキーの先渡し
  ///
  /// ショートカットの欄は、記録中の Shift-Tab を local event monitor で消費する。
  /// monitor どうしは呼ばれる順が決まらないため、どの monitor よりも先に呼ばれる場所で渡す。
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, let window = event.window as? EscapableWindow, window.keyNavigation.handle(event) { return }
    super.sendEvent(event)
  }
}
