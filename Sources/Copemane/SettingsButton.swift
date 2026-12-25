import AppKit

/// 左の一覧の下に置く、設定を開くボタン
@MainActor
final class SettingsButton: NSButton {
  let label = NSTextField(labelWithString: L10n.text("menu.settings"))
  let icon = NSImageView()
  let shortcut = NSTextField(labelWithString: "⌘,")
  var isHovered = false { didSet { refresh() } }
  override var isHighlighted: Bool { didSet { refresh() } }

  private let colors: Palette.Rows?
  private let run: () -> Void

  init(palette: Palette?, action run: @escaping () -> Void) {
    colors = palette?.sidebar
    self.run = run
    super.init(frame: .zero)
    title = ""
    isBordered = false
    refusesFirstResponder = true
    target = self
    action = #selector(press)
    toolTip = L10n.text("action.openSettings") + " ⌘,"
    // 読み上げ機能に届くのは、ボタンではなくセル
    cell?.setAccessibilityLabel(L10n.text("settings.title"))
    cell?.setAccessibilityHelp(L10n.text("action.openSettings"))

    icon.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
    icon.contentTintColor = colors?.icon ?? .controlAccentColor
    label.textColor = colors?.text ?? .labelColor
    label.lineBreakMode = .byTruncatingTail
    shortcut.font = .systemFont(ofSize: 11)
    for part in [icon, label, shortcut] {
      part.setAccessibilityElement(false)
      part.translatesAutoresizingMaskIntoConstraints = false
      addSubview(part)
    }
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      icon.widthAnchor.constraint(equalToConstant: 18),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
      label.trailingAnchor.constraint(lessThanOrEqualTo: shortcut.leadingAnchor, constant: -6),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    // ほかのアプリが前面でも、ポインタの出入りを検出
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    refresh()
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  @objc private func press() { run() }

  // MARK: - 見た目

  private func refresh() {
    let isActive = isHovered || isHighlighted
    shortcut.textColor = isActive ? colors?.text ?? .labelColor : colors?.secondaryText ?? .secondaryLabelColor
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    guard isHovered || isHighlighted else { return }
    let strength = colors == nil ? (isHighlighted ? 0.13 : 0.07) : (isHighlighted ? 0.2 : 0.12)
    (colors?.text ?? .labelColor).withAlphaComponent(strength).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
  }

  // MARK: - ポインタ

  /// 中の文字とアイコンの上でも、押す対象はボタン
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

  override func mouseEntered(with event: NSEvent) { isHovered = true }
  override func mouseExited(with event: NSEvent) { isHovered = false }
}
