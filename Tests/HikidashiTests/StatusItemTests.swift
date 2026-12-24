import AppKit
import Testing

@testable import Hikidashi

@MainActor
struct StatusItemTests {
  @Test("一時停止しても、アイコンを見分ける名前は変わらない")
  func identifierIsUnchangedWhilePaused() {
    let button = NSStatusBarButton()

    button.show(isPaused: false)
    let recording = (button.accessibilityIdentifier(), button.toolTip)
    button.show(isPaused: true)
    let paused = (button.accessibilityIdentifier(), button.toolTip)

    #expect(recording.0 == "Hikidashi.StatusItem")
    #expect(paused.0 == "Hikidashi.StatusItem")
    #expect(recording.1 != paused.1)
  }

  @Test("アイコンは、取っ手を抜いた引き出しと札を描く", arguments: [1, 2])
  func drawsDrawerWithCard(scale: Int) throws {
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

    // 描いた絵の不透明度。座標は左下が原点の pt
    func opacity(_ x: Int, _ y: Int) -> CGFloat? {
      bitmap.colorAt(x: x * scale, y: (18 - y) * scale - 1)?.alphaComponent
    }

    #expect(image.size == NSSize(width: 18, height: 18))
    #expect(image.isTemplate)
    #expect(opacity(9, 4) == 1, "前板")
    #expect(opacity(9, 6) == 0, "取っ手")
    #expect(opacity(9, 10) == 0, "前板と札の隙間")
    #expect(opacity(5, 11) == 1, "札")
    #expect(opacity(10, 13) == 1, "札のつまみ")
    #expect(opacity(5, 13) == 0, "つまみの左")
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
