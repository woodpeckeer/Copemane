import AppKit
import SwiftUI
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

  @Test(arguments: [("500", "600"), ("200", "300")])
  func historyIsKeptWhileTypingALimit(current: String, new: String) throws {
    let settings = try settingsWithHistory()
    let window = settingsWindow(settings)
    let field = try #require(fields(in: window.contentView!).first { $0.stringValue == current })
    window.makeFirstResponder(field)
    let editor = try #require(field.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    editor.insertText("", replacementRange: editor.selectedRange())
    wait()
    for character in new {
      editor.insertText(String(character), replacementRange: editor.selectedRange())
      wait()
      #expect(try store.rows(in: .history, query: "").count == 10)
    }
    window.close()
    wait()
    #expect(try store.rows(in: .history, query: "").count == 10)
    #expect([settings.rules.limit, settings.imageMegabytes].contains(Int(new)!))
  }

  @Test func loweredLimitsApplyWhenTheFieldIsLeft() throws {
    let settings = try settingsWithHistory()
    let window = settingsWindow(settings)
    for (current, new) in [("500", "12"), ("200", "3")] {
      let field = try #require(fields(in: window.contentView!).first { $0.stringValue == current })
      window.makeFirstResponder(field)
      let editor = try #require(field.currentEditor() as? NSTextView)
      editor.selectAll(nil)
      editor.insertText(new, replacementRange: editor.selectedRange())
      wait()
      window.makeFirstResponder(nil)
      wait()
    }
    #expect(settings.imageMegabytes == 12)
    #expect(settings.rules.limit == 3)
    #expect(try store.rows(in: .history, query: "").count == 3)
  }

  @Test func returnAppliesTheLimit() throws {
    let settings = try settingsWithHistory()
    let window = settingsWindow(settings)
    let field = try #require(fields(in: window.contentView!).first { $0.stringValue == "200" })
    window.makeFirstResponder(field)
    let editor = try #require(field.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    editor.insertText("3", replacementRange: editor.selectedRange())
    wait()
    #expect(settings.rules.limit == 200)
    editor.doCommand(by: #selector(NSResponder.insertNewline))
    wait()
    #expect(settings.rules.limit == 3)
    #expect(try store.rows(in: .history, query: "").count == 3)
  }

  @Test(arguments: [("", #selector(NSResponder.insertNewline)), ("3", #selector(NSResponder.cancelOperation))])
  func anEmptyOrCancelledLimitIsNotApplied(typed: String, key: Selector) throws {
    let settings = try settingsWithHistory()
    let window = settingsWindow(settings)
    let field = try #require(fields(in: window.contentView!).first { $0.stringValue == "200" })
    window.makeFirstResponder(field)
    let editor = try #require(field.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    editor.insertText(typed, replacementRange: editor.selectedRange())
    wait()
    editor.doCommand(by: key)
    wait()
    window.close()
    wait()
    #expect(settings.rules.limit == 200)
    #expect(field.stringValue == "200")
    #expect(try store.rows(in: .history, query: "").count == 10)
  }

  /// 6 MB の画像 5 枚と、文字 5 件の履歴
  private func settingsWithHistory() throws -> AppSettings {
    for i in 0..<5 {
      let image = ImageContent(png: Data(repeating: UInt8(i), count: 6_000_000), thumbnail: Data(), width: 10 + i, height: 10)
      try store.addImage(image, name: "", to: ItemGroup.unregisteredID, now: .now + Double(i))
      try store.addItem(name: "", body: "\(i)", to: ItemGroup.unregisteredID, now: .now - 100 + Double(i))
    }
    return settings()
  }
  private func settingsWindow(_ settings: AppSettings) -> NSWindow {
    let actions = SettingsActions(importFromMaccy: {}, backups: { [] }, restore: { _ in }, showFiles: {})
    let window = EscapableWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, actions: actions))
    wait()
    return window
  }
  private func fields(in view: NSView) -> [NSTextField] {
    if let field = view as? NSTextField, field.isEditable { return [field] }
    return view.subviews.flatMap(fields)
  }
  private func wait() { RunLoop.main.run(until: .now + 0.2) }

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
