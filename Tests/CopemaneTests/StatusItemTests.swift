import AppKit
import Testing

@testable import Copemane

@MainActor
struct StatusItemTests {
  @Test("一時停止しても、アイコンを見分ける名前は変わらない")
  func identifierIsUnchangedWhilePaused() {
    let button = NSStatusBarButton()

    button.show(isPaused: false)
    let recording = (button.accessibilityIdentifier(), button.toolTip)
    button.show(isPaused: true)
    let paused = (button.accessibilityIdentifier(), button.toolTip)

    #expect(recording.0 == "Copemane.StatusItem")
    #expect(paused.0 == "Copemane.StatusItem")
    #expect(recording.1 != paused.1)
  }

  @Test("アイコンは、取っ手を抜いた引き出しと、上に出た引用符を描く", arguments: [1, 2])
  func drawsDrawerWithQuotationMarks(scale: Int) throws {
    let button = NSStatusBarButton()
    button.show(isPaused: false)
    let image = try #require(button.image)
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 18 * scale, pixelsHigh: 18 * scale, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    bitmap.size = NSSize(width: 18, height: 18)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
    NSGraphicsContext.restoreGraphicsState()

    // 左下が原点の pt で見た不透明度
    func opacity(_ x: Int, _ y: Int) -> CGFloat? {
      bitmap.colorAt(x: x * scale, y: (18 - y) * scale - 1)?.alphaComponent
    }

    #expect(image.size == NSSize(width: 18, height: 18))
    #expect(image.isTemplate)
    #expect(opacity(9, 3) == 1, "前板")
    #expect(opacity(9, 5) == 0, "取っ手")
    #expect(opacity(6, 10) == 1, "左の引用符")
    #expect(opacity(12, 10) == 1, "右の引用符")
    #expect(opacity(9, 10) == 0, "引用符の間")
  }

  @Test("自動バックアップの失敗中だけ、右下の印と説明文を足す", arguments: [false, true])
  func backupFailureIsShown(isPaused: Bool) throws {
    let button = NSStatusBarButton()
    let state = L10n.text(isPaused ? "history.paused" : "app.name"), failure = L10n.text("status.backupFailed")

    for failed in [false, true, false] {
      button.show(isPaused: isPaused, backupFailed: failed)
      let image = try #require(button.image)
      #expect(image.isTemplate)
      #expect(image.size == NSSize(width: 18, height: 18))
      #expect(button.appearsDisabled == isPaused)
      #expect(button.toolTip == (failed ? "\(state)\n\(failure)" : state))
      #expect(image.accessibilityDescription == (failed ? "\(state)\(L10n.text("status.separator"))\(failure)" : state))
      let opacity = try opacities(of: image)
      #expect(opacity(3, 3) > 0.9, "前板の左")
      #expect((opacity(11, 7) < 0.1) == failed, "印の周りの隙間")
      #expect((opacity(14, 5) < 0.1) == failed, "「!」の棒")
      #expect(opacity(12, 4) > 0.9, "印の丸か、前板")
    }
  }

  /// 左下が原点の pt で見た不透明度
  private func opacities(of image: NSImage) throws -> (Int, Int) -> CGFloat {
    let scale = 2
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 18 * scale, pixelsHigh: 18 * scale, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    bitmap.size = NSSize(width: 18, height: 18)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
    NSGraphicsContext.restoreGraphicsState()
    return { x, y in bitmap.colorAt(x: x * scale, y: (18 - y) * scale - 1)?.alphaComponent ?? -1 }
  }

  @Test("メニューの失敗の行は、失敗中だけ設定の上に出て、設定を開く")
  func menuShowsTheBackupFailure() throws {
    let target = MenuTarget()
    let statusMenu = StatusMenu(target: target, actions: StatusMenu.Actions(
      open: #selector(MenuTarget.open), togglePause: #selector(MenuTarget.pause),
      openSettings: #selector(MenuTarget.settings), quit: #selector(MenuTarget.quit)))
    func shown() -> [String] { statusMenu.menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }.map(\.title) }
    let usual = ["menu.open", "menu.pause", "menu.settings", "menu.quit"].map { L10n.text($0) }

    #expect(shown() == usual)
    for (isPaused, failed) in [(false, true), (true, true), (true, false), (false, false)] {
      statusMenu.show(isPaused: isPaused, backupFailed: failed)
      #expect(shown() == (failed ? usual[..<2] + [L10n.text("menu.backupFailed")] + usual[2...] : usual))
      #expect(statusMenu.menu.items.filter { $0.state == .on }.map(\.title) == (isPaused ? [L10n.text("menu.pause")] : []))
    }
    let failure = try #require(statusMenu.menu.items.first { $0.title == L10n.text("menu.backupFailed") })
    #expect(failure.action == #selector(MenuTarget.settings))
    #expect(failure.target === target)
  }

  @Test("一時停止すると薄い表示と説明文に変わり、再開すると戻る")
  func pausedStateIsShown() {
    let button = NSStatusBarButton()

    for isPaused in [false, true, false] {
      button.show(isPaused: isPaused)
      let description = L10n.text(isPaused ? "history.paused" : "app.name")
      #expect(button.appearsDisabled == isPaused)
      #expect(button.toolTip == description)
      #expect(button.image?.accessibilityDescription == description)
    }
  }
}

private final class MenuTarget: NSObject {
  @objc func open() {}
  @objc func pause() {}
  @objc func settings() {}
  @objc func quit() {}
}
