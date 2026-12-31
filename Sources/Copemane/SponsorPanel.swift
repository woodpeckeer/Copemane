import AppKit

/// 寄付のお願いの小さなウインドウ
///
/// 使用中のアプリへの貼り付けのキーが届かなくなるのを防ぐため、クリックされるまでキー入力を受け取らない。
final class SponsorPanel: NSPanel, NSWindowDelegate {
  static let page = URL(string: "https://github.com/sponsors/woodpeckeer")!
  private static let margin: CGFloat = 20

  private let openPage: () -> Void
  private let onClose: (_ neverAsks: Bool) -> Void
  private let neverShowCheckbox = NSButton(checkboxWithTitle: L10n.text("sponsor.hide"), target: nil, action: nil)
  private var isClicked = false
  private lazy var keyNavigation = SettingsKeyNavigation(window: self)

  init(openPage: @escaping () -> Void, onClose: @escaping (_ neverAsks: Bool) -> Void) {
    self.openPage = openPage
    self.onClose = onClose
    super.init(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    title = L10n.text("app.name")
    level = .floating
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    delegate = self
    contentView = makeContent()
    setContentSize(contentView?.fittingSize ?? .zero)
  }

  /// 一覧のウインドウが閉じると、macOS は同じアプリの別のウインドウをキー入力の対象に選ぶことがある。
  override var canBecomeKey: Bool { isClicked }

  override func resignKey() {
    super.resignKey()
    isClicked = false
  }

  /// キー入力の対象を変えずに、画面の右上に表示する。
  func show(in area: NSRect) {
    setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - Self.margin, y: area.maxY - Self.margin))
    orderFrontRegardless()
  }

  /// macOS による位置の自動調整を使わず、指定した位置に表示する。
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

  private func makeContent() -> NSView {
    let icon = NSImageView(image: NSApp.applicationIconImage)
    icon.setAccessibilityElement(false)
    icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 48).isActive = true

    let heading = NSTextField(wrappingLabelWithString: L10n.text("sponsor.title"))
    heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    let detail = NSTextField(wrappingLabelWithString: L10n.text("sponsor.detail"))
    let texts = NSStackView(views: [heading, detail])
    texts.orientation = .vertical
    texts.alignment = .leading
    texts.spacing = 6
    let message = NSStackView(views: [icon, texts])
    message.alignment = .top
    message.spacing = 14

    let close = NSButton(title: L10n.text("menu.close"), target: self, action: #selector(performClose))
    let open = NSButton(title: L10n.text("sponsor.open"), target: self, action: #selector(openSponsorPage))
    let answers = NSStackView(views: [neverShowCheckbox, NSView(), close, open])
    answers.spacing = 10

    let content = NSStackView(views: [message, answers])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 18
    content.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 20, right: 20)
    content.widthAnchor.constraint(equalToConstant: 440).isActive = true
    for row in [message, answers] { row.widthAnchor.constraint(equalToConstant: 400).isActive = true }
    return content
  }

  @objc private func openSponsorPage() { openPage() }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { isClicked = true }
    if event.type == .keyDown {
      if event.keyCode == KeyCode.escape { return performClose(nil) }
      if keyNavigation.handle(event) { return }
    }
    super.sendEvent(event)
  }

  func windowWillClose(_ notification: Notification) {
    onClose(neverShowCheckbox.state == .on)
  }
}

extension NSRect {
  /// マウスのある画面の、メニューバーと Dock を除いた範囲
  @MainActor static var mouseScreen: NSRect {
    let mouse = NSEvent.mouseLocation
    return (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
  }
}
