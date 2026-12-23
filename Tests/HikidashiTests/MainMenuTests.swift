import AppKit
import Testing
@testable import Hikidashi

@MainActor
@Suite struct MainMenuTests {
  @Test func commandQQuits() throws {
    let menu = MainMenu.make(target: NSObject(), openSettings: Selector(("openSettings")))
    let items = menu.items.flatMap { $0.submenu?.items ?? [] }
    let quit = try #require(items.first { $0.keyEquivalent == "q" })
    #expect(quit.keyEquivalentModifierMask == .command)
    #expect(quit.action == #selector(NSApplication.terminate(_:)))
  }
}
