import AppKit
import Testing

@testable import Hikidashi

@MainActor
struct StatusItemTests {
  @Test("一時停止しても、アイコンを見分ける名前は変わらない")
  func identifierStaysWhilePaused() {
    let button = NSStatusBarButton()

    button.show(isPaused: false)
    let recording = (button.accessibilityIdentifier(), button.toolTip)
    button.show(isPaused: true)
    let paused = (button.accessibilityIdentifier(), button.toolTip)

    #expect(recording.0 == "Hikidashi.StatusItem")
    #expect(paused.0 == "Hikidashi.StatusItem")
    #expect(recording.1 != paused.1)
  }
}
