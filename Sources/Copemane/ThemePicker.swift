import AppKit
import SwiftUI

/// 配色 1 つを、ウインドウの縮図で選ぶラジオボタン
final class ThemeButton: NSButton {
  let theme: WindowStyle.Theme
  /// nil のときは、画面の明るさ
  var sampleAppearance: NSAppearance? { didSet { needsDisplay = true } }
  var isHovered = false { didSet { needsDisplay = true } }

  private static let ring = NSRect(x: 0, y: 0, width: 84, height: 58)

  override class var cellClass: AnyClass? {
    get { ThemeButtonCell.self }
    set {}
  }

  init(theme: WindowStyle.Theme) {
    self.theme = theme
    super.init(frame: .zero)
    setButtonType(.radio)
    title = L10n.text("settings.theme.\(theme.rawValue)")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  override var intrinsicContentSize: NSSize { NSSize(width: Self.ring.width, height: 76) }

  override func draw(_ dirtyRect: NSRect) {
    // 縮図
    let sample = Self.ring.insetBy(dx: 4, dy: 4)
    WindowSample.image(WindowStyle(theme: theme).palette, sampleAppearance)
      .draw(in: sample, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.7 : 1, respectFlipped: true, hints: nil)
    NSColor.separatorColor.setStroke()
    NSBezierPath(roundedRect: sample.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5).stroke()

    // 選択とポインタの輪
    let isSelected = state == .on
    if isSelected || isHovered {
      (isSelected ? NSColor.controlAccentColor : .quaternaryLabelColor).setStroke()
      let ring = NSBezierPath(roundedRect: Self.ring.insetBy(dx: 1.5, dy: 1.5), xRadius: 7.5, yRadius: 7.5)
      ring.lineWidth = 3
      ring.stroke()
    }

    // 名前
    let name = NSAttributedString(string: title, attributes: [
      .font: NSFont.systemFont(ofSize: 11, weight: isSelected ? .semibold : .regular),
      .foregroundColor: NSColor.labelColor
    ])
    name.draw(at: NSPoint(x: bounds.midX - name.size().width / 2, y: 62))
  }

  /// 同じ色の選択の枠と見分けるための、2pt の隙間
  private static let focusRing = ring.insetBy(dx: -2, dy: -2)
  override var focusRingMaskBounds: NSRect { Self.focusRing }
  override func drawFocusRingMask() { NSBezierPath(roundedRect: Self.focusRing, xRadius: 11, yRadius: 11).fill() }

  override func mouseEntered(with event: NSEvent) { isHovered = true }
  override func mouseExited(with event: NSEvent) { isHovered = false }

  override func keyDown(with event: NSEvent) {
    guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return super.keyDown(with: event) }
    let buttons = superview as? ThemeButtons
    switch event.specialKey {
    case .leftArrow?, .upArrow?: buttons?.selectNeighbor(of: self, by: -1)
    case .rightArrow?, .downArrow?: buttons?.selectNeighbor(of: self, by: 1)
    default: super.keyDown(with: event)
    }
  }
}

/// 枠の中のどこでも押せるセル
private final class ThemeButtonCell: NSButtonCell {
  override func hitTest(for event: NSEvent, in cellFrame: NSRect, of controlView: NSView) -> NSCell.HitResult {
    cellFrame.contains(controlView.convert(event.locationInWindow, from: nil)) ? [.contentArea, .trackableArea] : []
  }
}

final class ThemeButtons: NSStackView {
  var onPick: (WindowStyle.Theme) -> Void = { _ in }
  var buttons: [ThemeButton] { arrangedSubviews.compactMap { $0 as? ThemeButton } }

  init() {
    super.init(frame: .zero)
    spacing = 10
    for theme in WindowStyle.Theme.allCases {
      let button = ThemeButton(theme: theme)
      button.target = self
      button.action = #selector(press)
      addArrangedSubview(button)
    }
    setAccessibilityElement(true)
    setAccessibilityRole(.radioGroup)
    setAccessibilityLabel(L10n.text("settings.theme"))
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func show(_ theme: WindowStyle.Theme, appearance: NSAppearance?) {
    for button in buttons {
      button.state = button.theme == theme ? .on : .off
      button.sampleAppearance = appearance
    }
  }

  func selectNeighbor(of button: ThemeButton, by step: Int) {
    guard let index = buttons.firstIndex(of: button), buttons.indices.contains(index + step) else { return }
    let next = buttons[index + step]
    window?.makeFirstResponder(next)
    next.performClick(nil)
  }

  @objc private func press(_ sender: ThemeButton) { onPick(sender.theme) }
}

struct ThemePicker: NSViewRepresentable {
  @Binding var theme: WindowStyle.Theme
  let appearance: NSAppearance?

  func makeNSView(context: Context) -> ThemeButtons { ThemeButtons() }

  func updateNSView(_ view: ThemeButtons, context: Context) {
    view.onPick = { theme = $0 }
    view.show(theme, appearance: appearance)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: ThemeButtons, context: Context) -> CGSize? { nsView.fittingSize }
}
