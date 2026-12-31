import AppKit
import CopemaneCore
import Testing
@testable import Copemane

/// キー入力の対象にならないウインドウ
///
/// アプリのウインドウを使うと、テスト中の Mac の操作で閉じ、ほかのアプリへのキー入力も奪う。
private final class NonKeyWindow: NSWindow {
  var controller: MainViewController?

  override var canBecomeKey: Bool { false }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, controller?.handle(event) == true { return }
    if event.type == .leftMouseDown, controller?.closePicker(forClickAt: event.locationInWindow) == true { return }
    super.sendEvent(event)
  }
}

/// アプリと同じ中身を、画面の外に表示したウインドウ
@MainActor
final class OffscreenAppWindow {
  let store: Store
  let model: MainModel
  let window: NSWindow
  let controller: MainViewController
  var items: NSTableView { controller.items.table }
  var groups: NSTableView { controller.groupList.table }

  init(_ style: Copemane.WindowStyle, store: Store) throws {
    self.store = store
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .withUniqueName())
    controller = MainViewController(model: model, palette: style.palette)
    let window = NonKeyWindow(
      contentRect: NSRect(origin: NSPoint(x: -3000, y: -3000), size: PanelController.defaultSize),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.animationBehavior = .none
    // Mission Control やデスクトップの切り替えで、縮んだり隠れたりしないようにする。
    window.collectionBehavior = [.stationary, .canJoinAllSpaces]
    window.appearance = style.appearance
    window.contentView = controller.view
    window.controller = controller
    self.window = window
    let frame = window.frame
    try #require(NSScreen.screens.allSatisfy { !$0.frame.intersects(frame) })
    model.resetForOpening()
    window.orderFrontRegardless()
  }

  func close() { window.close() }

  // MARK: - 操作

  /// 最後のクリックの時刻。処理の遅れがダブルクリックの判定に影響しないよう、実際の時刻を使わない。
  private var clickTime: TimeInterval = 1000

  func click(_ table: NSTableView, row: Int, count: Int = 1, flags: NSEvent.ModifierFlags = []) throws {
    try #require(row < table.numberOfRows)
    clickTime += count == 1 ? 60 : 0.1
    let time = clickTime
    let point = table.convert(NSPoint(x: 60, y: table.rect(ofRow: row).midY), to: nil)
    let number = window.windowNumber
    // クリックのイベントをランループの外で送ると、後の確認が実行されないままテストが成功になる。
    RunLoop.main.perform {
      MainActor.assumeIsolated {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          guard let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: flags, timestamp: time, windowNumber: number,
            context: nil, eventNumber: 0, clickCount: count, pressure: 1)
          else { return }
          NSApp.postEvent(event, atStart: false)
        }
        guard let end = NSEvent.otherEvent(
          with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: time, windowNumber: number,
          context: nil, subtype: 0, data1: 0, data2: 0)
        else { return }
        NSApp.postEvent(end, atStart: false)
      }
    }
    let deadline = Date.now + 5
    while let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
      if event.type == .applicationDefined, event.windowNumber == number { return }
      NSApp.sendEvent(event)
    }
    Issue.record("クリックの処理が終わらない")
  }

  func doubleClick(_ table: NSTableView, row: Int) throws {
    try click(table, row: row)
    try click(table, row: row, count: 2)
  }

  /// ⌘ と文字のキー。アプリはキーコードではなく文字で判定する。
  func pressCommand(_ letter: String) throws { try press(0, .command, characters: letter) }

  func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], characters: String = "") throws {
    window.sendEvent(try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
      isARepeat: false, keyCode: code)))
  }

  /// キーのイベントで打つと、使っている人の日本語入力の状態で結果が変わる。
  func type(_ text: String) throws {
    let editor = try #require(window.firstResponder as? NSTextView)
    editor.insertText(text, replacementRange: editor.selectedRange())
  }

  // MARK: - 表示の確認

  /// 画像で背景に選択の色が付いている、項目の一覧の行
  func highlightedRows() throws -> [Int] {
    let screenshot = try capture()
    func color(y: CGFloat) -> [UInt8] {
      let point = items.convert(NSPoint(x: 330, y: y), to: nil)
      return screenshot.color(x: Int(point.x), y: Int(window.frame.height - point.y))
    }
    let empty = color(y: items.rect(ofRow: items.numberOfRows - 1).maxY + 10)
    return (0..<items.numberOfRows).filter { row in
      zip(color(y: items.rect(ofRow: row).midY), empty).contains { abs(Int($0) - Int($1)) > Screenshot.tolerance }
    }
  }

  /// 表示中の画像が、一覧を作り直して全体を描き直した画像と同じか。
  func expectDisplayMatchesRedraw(_ step: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let shown = try capture()
    if model.editing == nil {
      controller.groupList.reload()
      controller.items.reload()
    }
    redraw(controller.view)
    let fresh = try capture()
    guard let area = shown.difference(from: fresh, ignoring: caretArea) else { return }
    let folder = FileManager.default.temporaryDirectory.appending(path: "CopemaneScreens-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try shown.png().write(to: folder.appending(path: "shown.png"))
    try fresh.png().write(to: folder.appending(path: "fresh.png"))
    Issue.record("\(step): 描き直した画像と違う範囲 \(area)、\(folder.path)", sourceLocation: sourceLocation)
  }

  private func redraw(_ view: NSView) {
    view.needsDisplay = true
    view.subviews.forEach(redraw)
  }

  /// 点滅するカーソルのある欄
  private var caretArea: NSRect? {
    guard let editor = window.firstResponder as? NSTextView else { return nil }
    let frame = editor.convert(editor.bounds, to: nil)
    return NSRect(x: frame.minX, y: window.frame.height - frame.maxY, width: frame.width, height: frame.height)
  }

  /// 続けて撮った 2 枚が、同じ画像になるまで待つ。
  func capture() throws -> Screenshot {
    window.displayIfNeeded()
    CATransaction.flush()
    var last: Screenshot?
    for _ in 0..<100 {
      RunLoop.main.run(until: .now + 0.05)
      let next = try Screenshot(of: window)
      // Mission Control などで縮んでいる間は撮り直す。
      guard next.size == window.frame.size else { continue }
      if let last, last.difference(from: next, ignoring: caretArea) == nil { return next }
      last = next
    }
    throw UnstableDisplay()
  }
}

/// 表示が変わり続け、画像を比べられない。
struct UnstableDisplay: Error {}

/// ウインドウの、実際に表示されている画像
struct Screenshot {
  private let image: CGImage
  private let bytes: [UInt8]

  private typealias CreateImage = @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?

  /// ビューやレイヤーから作る画像には描き残しが写らないため、表示中の画像を撮る。
  @MainActor init(of window: NSWindow) throws {
    // SDK では使用不可になっているため、dlsym で取り出す。自分のウインドウなら、画面収録の許可は要らない。
    let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
    let options = CGWindowImageOption([.boundsIgnoreFraming, .nominalResolution]).rawValue
    image = try #require(unsafeBitCast(symbol, to: CreateImage.self)(
      .null, CGWindowListOption.optionIncludingWindow.rawValue, CGWindowID(window.windowNumber), options)?.takeRetainedValue())
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let size = (width: image.width, height: image.height), image = image
    try bytes.withUnsafeMutableBytes { buffer in
      let context = try #require(CGContext(
        data: buffer.baseAddress, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: size.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
    }
    self.bytes = bytes
  }

  var size: NSSize { NSSize(width: image.width, height: image.height) }

  /// 左上を原点とする位置の、赤・緑・青
  func color(x: Int, y: Int) -> [UInt8] { Array(bytes[(y * image.width + x) * 4..<(y * image.width + x) * 4 + 3]) }

  /// 同じ色とみなす差。文字の輪郭では、赤・緑・青の値（0〜255）が描くたびに 6 ほど変わる。
  static let tolerance = 16

  /// 色の違う範囲。同じなら nil。
  func difference(from other: Screenshot, ignoring ignored: NSRect?) -> NSRect? {
    guard size == other.size else { return NSRect(origin: .zero, size: size) }
    guard bytes != other.bytes else { return nil }
    // ウインドウの縁の 1 画素は、まれに透けて写る。
    let inside = NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
    var area: NSRect?
    for index in stride(from: 0, to: bytes.count, by: 4) {
      guard (0..<3).contains(where: { abs(Int(bytes[index + $0]) - Int(other.bytes[index + $0])) > Self.tolerance }) else { continue }
      let pixel = NSRect(x: index / 4 % image.width, y: index / 4 / image.width, width: 1, height: 1)
      guard inside.contains(pixel), ignored?.intersects(pixel) != true else { continue }
      area = area?.union(pixel) ?? pixel
    }
    return area
  }

  func png() throws -> Data { try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])) }
}
