import AppKit
import SwiftUI

/// 設定の画面のボタン
///
/// SwiftUI の Button は、「キーボードナビゲーション」がオフの間、フォーカスを受け取れない。
struct PushButton: NSViewRepresentable {
  let title: String
  /// 読み上げ用の名前
  var accessibilityName: String?
  let action: () -> Void

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSButton {
    NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.press))
  }

  func updateNSView(_ button: NSButton, context: Context) {
    context.coordinator.action = action
    button.title = title
    if let accessibilityName { button.cell?.setAccessibilityLabel(accessibilityName) }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSButton, context: Context) -> CGSize? { nsView.intrinsicContentSize }

  @MainActor final class Coordinator: NSObject {
    var action: () -> Void = {}
    @objc func press() { action() }
  }
}

/// 設定の画面のメニューのボタン
///
/// 標準の描き方では灰色の枠が付くため、SwiftUI の grouped Form と同じ見た目に描く。
final class SettingsMenuButton: NSPopUpButton {
  private var textFont: NSFont { .systemFont(ofSize: NSFont.systemFontSize) }
  private var shownTitle: String { (pullsDown ? itemArray.first?.title : titleOfSelectedItem) ?? "" }

  override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

  override var intrinsicContentSize: NSSize {
    let width = (shownTitle as NSString).size(withAttributes: [.font: textFont]).width
    // 左の余白、文字、間、丸、右の余白
    return NSSize(width: (12 + width + 12 + 20 + 3.5).rounded(), height: 24)
  }

  override func draw(_ dirtyRect: NSRect) {
    // SwiftUI のメニューの表示位置とのずれの補正
    let shift: CGFloat = pullsDown ? 0 : 0.5
    let text = NSAttributedString(string: shownTitle, attributes: [.font: textFont, .foregroundColor: NSColor.labelColor])
    text.draw(at: NSPoint(x: 12 + shift, y: (bounds.height - text.size().height) / 2 + shift))

    let circle = NSRect(x: bounds.maxX - 23.5, y: (bounds.height - 20) / 2 + shift, width: 20, height: 20)
    (isHighlighted ? NSColor.systemFill : .secondarySystemFill).setFill()
    NSBezierPath(ovalIn: circle).fill()

    let configuration = NSImage.SymbolConfiguration(pointSize: pullsDown ? 8.5 : 10, weight: .bold)
    let name = pullsDown ? "chevron.down" : "chevron.up.chevron.down"
    if let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
      let size = image.size
      let tinted = NSImage(size: size, flipped: false) { rect in
        image.draw(in: rect)
        NSColor.labelColor.set()
        rect.fill(using: .sourceIn)
        return true
      }
      let center = NSPoint(x: circle.midX + 0.5 - shift, y: circle.midY - 0.5)
      tinted.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
  }

  override var focusRingMaskBounds: NSRect { bounds }
  override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
}

/// 値を 1 つ選ぶメニュー
struct ChoiceMenu<Value: Hashable>: NSViewRepresentable {
  let label: String
  let values: [Value]
  let name: (Value) -> String
  @Binding var selection: Value

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> SettingsMenuButton {
    let button = SettingsMenuButton(frame: .zero, pullsDown: false)
    button.isBordered = false
    button.addItems(withTitles: values.map(name))
    button.target = context.coordinator
    button.action = #selector(Coordinator.pick)
    button.cell?.setAccessibilityLabel(label)
    return button
  }

  func updateNSView(_ button: SettingsMenuButton, context: Context) {
    context.coordinator.onPick = { selection = values[$0] }
    button.selectItem(at: values.firstIndex(of: selection) ?? 0)
    button.invalidateIntrinsicContentSize()
    button.needsDisplay = true
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: SettingsMenuButton, context: Context) -> CGSize? { nsView.intrinsicContentSize }

  @MainActor final class Coordinator: NSObject {
    var onPick: (Int) -> Void = { _ in }
    @objc func pick(_ sender: NSPopUpButton) { onPick(sender.indexOfSelectedItem) }
  }
}

/// 選んだ操作を実行するメニュー
struct ActionMenu: NSViewRepresentable {
  let title: String
  let items: [(title: String, run: () -> Void)]

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> SettingsMenuButton {
    let button = SettingsMenuButton(frame: .zero, pullsDown: true)
    button.isBordered = false
    return button
  }

  func updateNSView(_ button: SettingsMenuButton, context: Context) {
    context.coordinator.actions = items.map(\.run)
    button.removeAllItems()
    // 閉じているときの見出し
    button.menu?.addItem(withTitle: title, action: nil, keyEquivalent: "")
    for (index, item) in items.enumerated() {
      let entry = NSMenuItem(title: item.title, action: #selector(Coordinator.run), keyEquivalent: "")
      entry.target = context.coordinator
      entry.tag = index
      button.menu?.addItem(entry)
    }
    button.invalidateIntrinsicContentSize()
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: SettingsMenuButton, context: Context) -> CGSize? { nsView.intrinsicContentSize }

  @MainActor final class Coordinator: NSObject {
    var actions: [() -> Void] = []
    @objc func run(_ sender: NSMenuItem) { actions[sender.tag]() }
  }
}
