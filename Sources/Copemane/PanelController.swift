import AppKit

/// 使用中のアプリを前面に残したまま、窓を開閉する。
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
  static let defaultSize = NSSize(width: 720, height: 460)
  private static let minimumSize = NSSize(width: 600, height: 360)
  private static let sizeKey = "panelSize"

  private(set) var controller: MainViewController
  private let model: MainModel
  private let defaults: UserDefaults
  private let panel: Panel
  var onClose: () -> Void = {}

  var style: WindowStyle {
    didSet {
      panel.appearance = style.appearance
      if style.theme != oldValue.theme { rebuild() }
    }
  }

  init(model: MainModel, defaults: UserDefaults, style: WindowStyle = WindowStyle()) {
    self.model = model
    self.defaults = defaults
    self.style = style
    controller = MainViewController(model: model, palette: style.palette)
    let saved = defaults.string(forKey: Self.sizeKey).map(NSSizeFromString) ?? Self.defaultSize
    let size = NSSize(width: max(saved.width, Self.minimumSize.width), height: max(saved.height, Self.minimumSize.height))
    panel = Panel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled, .nonactivatingPanel, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false
    )
    super.init()
    panel.title = L10n.text("app.name")
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.animationBehavior = .none
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    panel.appearance = style.appearance
    panel.minSize = Self.minimumSize
    show(controller, size: size)
    panel.delegate = self
    panel.keyHandler = { [weak self] in self?.controller.handle($0) ?? false }
    panel.clickHandler = { [weak self] in self?.controller.closePicker(forClickAt: $0.locationInWindow) ?? false }
    model.onClose = { [weak self] in self?.close() }
  }

  private func show(_ controller: MainViewController, size: NSSize) {
    panel.contentViewController = controller
    panel.setContentSize(size)
  }

  /// 編集中の文字を引き継いで、窓の中身を作り直す。
  private func rebuild() {
    controller.closePicker()
    model.readDraft()
    let size = panel.contentLayoutSize
    controller = MainViewController(model: model, palette: style.palette)
    show(controller, size: size)
    // 編集の欄は、配置が済むまで窓に入らない。
    controller.view.layoutSubtreeIfNeeded()
    model.onReload()
    model.onEditingChange()
  }

  var isOpen: Bool { panel.isVisible }

  /// 最初の 1 回も速く開けるよう、透明なまま一度だけ出しておく。
  func prepare() {
    model.resetForOpening()
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    panel.displayIfNeeded()
    panel.orderOut(nil)
    panel.alphaValue = 1
  }

  func toggle() { isOpen ? close() : open() }

  func open() {
    controller.closePicker()
    model.resetForOpening()
    moveToMouseScreen()
    panel.makeKeyAndOrderFront(nil)
    controller.moveFirstResponder()
  }

  func close() {
    guard model.finishEditing() else { return }
    controller.closePicker()
    controller.settingsButton.isHovered = false
    panel.orderOut(nil)
    onClose()
  }

  /// 画面の中央より少し上に出す。
  private func moveToMouseScreen() {
    let mouse = NSEvent.mouseLocation
    guard let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
    let size = panel.frame.size
    panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: min(area.midY - size.height / 2 + area.height * 0.08, area.maxY - size.height)))
  }

  /// 窓がキー入力の対象から外れたら閉じる。
  func focusLeftPanel() {
    if !controller.isDragging { close() }
  }

  func windowDidResignKey(_ notification: Notification) { focusLeftPanel() }

  func windowDidEndLiveResize(_ notification: Notification) {
    defaults.set(NSStringFromSize(panel.contentLayoutSize), forKey: Self.sizeKey)
  }
}

private final class Panel: NSPanel {
  var keyHandler: (NSEvent) -> Bool = { _ in false }
  var clickHandler: (NSEvent) -> Bool = { _ in false }

  var contentLayoutSize: NSSize { contentView?.frame.size ?? frame.size }

  override var canBecomeKey: Bool { true }

  // メニューのキーより先に、窓の操作を調べる。
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.type == .keyDown, keyHandler(event) { return true }
    return super.performKeyEquivalent(with: event)
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, keyHandler(event) { return }
    if [.leftMouseDown, .rightMouseDown].contains(event.type), clickHandler(event) { return }
    super.sendEvent(event)
  }
}
