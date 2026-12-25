import AppKit

/// 一覧に出す行が無いときの説明とボタン。
@MainActor
final class EmptyStateView: NSStackView {
  private let model: MainModel
  private let textColor, secondaryColor: NSColor

  init(model: MainModel, palette: Palette?) {
    self.model = model
    textColor = palette?.items.text ?? .labelColor
    secondaryColor = palette?.items.secondaryText ?? .secondaryLabelColor
    super.init(frame: .zero)
    orientation = .vertical
    spacing = 10
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func refresh() {
    let state = model.emptyState
    isHidden = state == nil
    arrangedSubviews.forEach { $0.removeFromSuperview() }
    switch state {
    case .nothingSaved:
      addText("empty.none", detail: "empty.none.detail")
      addButtons([("item.add", { [model] in model.perform(.newItem) }), ("settings.import", { [model] in model.onImport() })])
    case .emptyGroup: addText("empty.group")
    case .emptyHistory: addText("empty.history")
    case .noClipboardAccess:
      addText("history.noAccess", detail: "history.noAccess.detail")
      addButtons([("history.openSettings", { [model] in model.onOpenPrivacySettings() })])
    case .paused: addText("history.paused")
    case .noResults(let query):
      addLabel(L10n.text("empty.search", query), font: .systemFont(ofSize: 14, weight: .medium), color: textColor)
      if model.scope != .all { addButtons([("empty.searchAll", { [model] in model.select(scope: .all) })]) }
    case nil: break
    }
  }

  private func addText(_ title: String, detail: String? = nil) {
    addLabel(L10n.text(title), font: .systemFont(ofSize: 14, weight: .medium), color: textColor)
    if let detail { addLabel(L10n.text(detail), font: .systemFont(ofSize: 12), color: secondaryColor) }
  }

  private func addLabel(_ text: String, font: NSFont, color: NSColor) {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = font
    label.textColor = color
    label.alignment = .center
    label.isSelectable = false
    label.preferredMaxLayoutWidth = 360
    addArrangedSubview(label)
  }

  private func addButtons(_ buttons: [(String, () -> Void)]) {
    addArrangedSubview(NSStackView(views: buttons.map { ActionButton(title: L10n.text($0), action: $1) }))
  }
}

/// 押してもキー入力の対象が移らないボタン。
@MainActor
final class ActionButton: NSButton {
  private let run: () -> Void

  init(title: String, action run: @escaping () -> Void) {
    self.run = run
    super.init(frame: .zero)
    self.title = title
    bezelStyle = .push
    refusesFirstResponder = true
    target = self
    action = #selector(press)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  @objc private func press() { run() }
}
