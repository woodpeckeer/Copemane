import AppKit
import KeyboardShortcuts

/// メニューバーのアイコンから開くメニュー
@MainActor
final class StatusMenu {
  struct Actions {
    let open: Selector
    let togglePause: Selector
    let openSettings: Selector
    let quit: Selector
  }

  let menu = NSMenu()
  private let pause: NSMenuItem
  private let backupFailure: NSMenuItem

  init(target: AnyObject, actions: Actions) {
    let open = NSMenuItem(title: L10n.text("menu.open"), action: actions.open, keyEquivalent: "")
    open.setShortcut(for: .toggle)
    pause = NSMenuItem(title: L10n.text("menu.pause"), action: actions.togglePause, keyEquivalent: "")
    // 失敗の説明と対処は、設定の画面に表示する。
    backupFailure = NSMenuItem(title: L10n.text("menu.backupFailed"), action: actions.openSettings, keyEquivalent: "")
    backupFailure.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
    backupFailure.isHidden = true
    menu.items = [
      open,
      pause,
      .separator(),
      backupFailure,
      NSMenuItem(title: L10n.text("menu.settings"), action: actions.openSettings, keyEquivalent: ""),
      .separator(),
      NSMenuItem(title: L10n.text("menu.quit"), action: actions.quit, keyEquivalent: "q"),
    ]
    for item in menu.items { item.target = target }
  }

  func show(isPaused: Bool, backupFailed: Bool) {
    pause.state = isPaused ? .on : .off
    backupFailure.isHidden = !backupFailed
  }
}
