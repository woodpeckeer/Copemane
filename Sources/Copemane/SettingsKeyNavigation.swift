import AppKit
import KeyboardShortcuts

/// 設定の画面と寄付のお願いのキー操作
///
/// macOS の標準の Tab は、「キーボードナビゲーション」がオフの間、入力欄にしか移らないため、アプリが移す。
@MainActor
final class SettingsKeyNavigation {
  private unowned let window: NSWindow
  /// 最後にフォーカスがあった部品と、当時の並び
  private var lastFocused: NSControl?
  private var lastOrder: [NSControl] = []

  init(window: NSWindow) { self.window = window }

  /// 開いた直後のフォーカス
  ///
  /// ショートカットの欄は、フォーカスが入ると記録を始めるため飛ばす。
  func focusFirst() {
    guard let first = tabStops.first(where: { !($0 is KeyboardShortcuts.RecorderCocoa) }) else { return }
    focus(first)
  }

  /// 次の Tab の起点の記録
  func rememberFocus() {
    guard let focused else { return }
    lastFocused = focused
    lastOrder = tabStops
  }

  /// 移動と操作のキーの処理
  ///
  /// - Returns: キーを消費したら true
  func handle(_ event: NSEvent) -> Bool {
    // 日本語入力の変換中は対象外
    guard event.window === window, (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch (event.keyCode, modifiers) {
    case (KeyCode.tab, []): move(by: 1)
    case (KeyCode.tab, .shift): move(by: -1)
    case (KeyCode.space, []): return press(focused, isRepeat: event.isARepeat)
    case (KeyCode.down, []), (KeyCode.up, []):
      guard focused is NSPopUpButton else { return false }
      return press(focused, isRepeat: event.isARepeat)
    default: return false
    }
    return true
  }

  /// 上から順。同じ高さなら左から順
  private var tabStops: [NSControl] {
    guard let content = window.contentView else { return [] }
    func verticalPosition(_ control: NSControl) -> CGFloat { control.convert(control.bounds, to: nil).midY }
    func leftEdge(_ control: NSControl) -> CGFloat { control.convert(control.bounds, to: nil).minX }
    return Self.controls(in: content).sorted { (verticalPosition($0), -leftEdge($0)) > (verticalPosition($1), -leftEdge($1)) }
  }

  private static func controls(in view: NSView) -> [NSControl] {
    if view.isHidden { return [] }
    switch view {
    // 選択中の縮図
    case let button as ThemeButton: return button.state == .on ? [button] : []
    case let field as NSTextField: return field.isEditable ? [field] : []
    case let control as NSControl where control is NSButton || control is NSSwitch: return control.isEnabled ? [control] : []
    default: return view.subviews.flatMap(controls)
    }
  }

  private var focused: NSControl? {
    let responder = window.firstResponder
    return (responder as? NSTextView)?.delegate as? NSControl ?? responder as? NSControl
  }

  private func move(by step: Int) {
    let stops = tabStops
    guard !stops.isEmpty else { return }
    let origin = focused ?? lastFocused
    // 選択から外れた縮図からは、選択中の縮図を起点にする
    let next = if let current = stops.firstIndex(where: { $0 === origin || ($0 is ThemeButton && origin is ThemeButton) }) {
      current + step
    } else if let lastFocused, let lost = lastOrder.firstIndex(of: lastFocused) {
      // 消えた部品の隣
      step > 0
        ? stops.firstIndex { lastOrder[lost...].contains($0) } ?? 0
        : stops.lastIndex { lastOrder[..<lost].contains($0) } ?? -1
    } else {
      step > 0 ? 0 : -1
    }
    focus(stops[(next + stops.count) % stops.count])
  }

  private func focus(_ control: NSControl) {
    window.makeFirstResponder(control)
    control.scrollToVisible(control.bounds.insetBy(dx: 0, dy: -20))
  }

  private func press(_ control: NSControl?, isRepeat: Bool) -> Bool {
    guard let control, !(control is NSTextField) else { return false }
    if isRepeat { return true }
    control.performClick(nil)
    // 行の削除でボタンが消えた後の移り先
    window.layoutIfNeeded()
    if control.window == nil { move(by: 1) }
    return true
  }
}
