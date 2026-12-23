import Foundation
@testable import HikidashiCore
import Testing
@testable import Hikidashi

@MainActor
@Suite struct SettingsTests {
  let defaults = MemoryDefaults()
  let store: Store
  init() throws { store = try Store.inMemory() }
  private func settings() -> AppSettings { AppSettings(defaults: defaults, recorder: HistoryRecorder(store: store)) }

  @Test func startsWithTheDesignedValues() {
    #expect(settings().rules == RecordingRules(limit: 200, ignoredApps: [], recordsUniversalClipboard: true, isPaused: false))
  }

  @Test func rulesSurviveRelaunch() {
    let rules = RecordingRules(limit: 50, ignoredApps: ["com.example.a"], recordsUniversalClipboard: false, isPaused: true)
    settings().rules = rules
    #expect(settings().rules == rules)
  }

  @Test func limitIsAtLeastOne() {
    let settings = settings()
    settings.rules.limit = 0
    #expect(settings.rules.limit == 1)
    settings.rules.limit = -5
    #expect(self.settings().rules.limit == 1)
  }

  @Test func loweringLimitTrimsHistory() throws {
    for i in 0..<5 { _ = try store.addItem(name: "", body: "\(i)", to: ItemGroup.unregisteredID, now: .now + Double(i)) }
    settings().rules.limit = 2
    #expect(try store.rows(in: .history, query: "").map(\.preview) == ["4", "3"])
  }

  @Test(arguments: [(-9_300_000_000_000_000, 10), (0, 10), (300, 300), (Int.max, 1_000_000)])
  func imageLimitStaysInRange(typed: Int, expected: Int) {
    let settings = settings()
    settings.imageMegabytes = typed
    #expect(settings.imageMegabytes == expected)
    #expect(self.settings().imageMegabytes == expected)
  }

  @Test(arguments: [(-1, 10), (Int.max, 1_000_000)])
  func savedImageLimitIsPutInRange(saved: Int, expected: Int) {
    defaults.set(saved, forKey: "historyImageMegabytes")
    #expect(settings().imageMegabytes == expected)
  }

  @Test func loweringTheImageLimitTrimsImages() throws {
    for i in 0..<3 {
      let image = ImageContent(png: Data(repeating: UInt8(i), count: 6_000_000), thumbnail: Data(), width: 10 + i, height: 10)
      try store.addImage(image, name: "", to: ItemGroup.unregisteredID, now: .now + Double(i))
    }
    settings().imageMegabytes = 12
    #expect(try store.rows(in: .history, query: "").map { $0.image?.width } == [12, 11])
  }

  @Test func secondInstanceCannotTakeTheLock() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    var first = try InstanceLock(folder: folder)
    #expect(first != nil)
    #expect(try InstanceLock(folder: folder) == nil)
    first = nil
    #expect(try InstanceLock(folder: folder) != nil)
  }
}
