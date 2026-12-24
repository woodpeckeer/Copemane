import AppKit
import HikidashiCore
import Testing
@testable import Hikidashi

@MainActor
@Suite struct ClipboardTests {
  let pasteboard = NSPasteboard.withUniqueName()
  let store: Store
  let monitor: ClipboardMonitor

  init() throws {
    store = try Store.inMemory()
    monitor = ClipboardMonitor(pasteboard: pasteboard, recorder: HistoryRecorder(store: store), rules: { .init() }, frontmostApp: { "com.example.editor" })
  }

  private func copy(_ text: String, marks: [String] = []) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    for mark in marks { pasteboard.setString("", forType: .init(mark)) }
  }
  private func history() throws -> [String] { try store.rows(in: .history, query: "").map(\.preview) }

  @Test func copiedTextIsRecorded() throws {
    var changes = 0
    monitor.onChange = { changes += 1 }
    copy("コピーした文字")
    monitor.check()
    #expect(try history() == ["コピーした文字"])
    #expect(changes == 1)
  }

  @Test func ownWritesAreNotRecorded() throws {
    ClipboardWriter().write("自分で載せた文字", to: pasteboard)
    monitor.check()
    #expect(pasteboard.string(forType: .string) == "自分で載せた文字")
    #expect(try history().isEmpty)
  }

  @Test func concealedTextIsNeverRead() throws {
    let provider = ReadCounter()
    let item = NSPasteboardItem()
    item.setDataProvider(provider, forTypes: [.string])
    item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    pasteboard.clearContents()
    pasteboard.writeObjects([item])
    monitor.check()
    #expect(provider.reads == 0)
    #expect(try history().isEmpty)
  }

  @Test func contentsReplacedBeforeReadingAreNotRecorded() throws {
    var isReplaced = false
    let monitor = ClipboardMonitor(
      pasteboard: pasteboard, recorder: HistoryRecorder(store: store), rules: { .init() },
      frontmostApp: {
        if !isReplaced { copy("秘密", marks: ["org.nspasteboard.ConcealedType"]) }
        isReplaced = true
        return nil
      })
    copy("前の中身")
    monitor.check()
    monitor.check()
    #expect(try history().isEmpty)
  }

  @Test func unchangedPasteboardIsIgnored() throws {
    copy("a")
    monitor.check()
    let id = try store.rows(in: .history, query: "").first?.id
    try store.delete([#require(id)])
    monitor.check()
    #expect(try history().isEmpty)
  }

  @Test func contentsBeforeLaunchAreNotRecorded() throws {
    copy("起動前")
    let late = ClipboardMonitor(pasteboard: pasteboard, recorder: HistoryRecorder(store: store), rules: { .init() }, frontmostApp: { nil })
    late.check()
    #expect(try history().isEmpty)
  }

  @Test func ignoredAppIsPassedToTheRules() throws {
    let monitor = ClipboardMonitor(
      pasteboard: pasteboard, recorder: HistoryRecorder(store: store),
      rules: { RecordingRules(ignoredApps: ["com.example.editor"]) }, frontmostApp: { "com.example.editor" })
    copy("a")
    monitor.check()
    #expect(try history().isEmpty)
  }
}

private final class ReadCounter: NSObject, NSPasteboardItemDataProvider {
  nonisolated(unsafe) var reads = 0
  func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
    reads += 1
    item.setString("秘密", forType: type)
  }
}
