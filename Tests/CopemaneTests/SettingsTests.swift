import AppKit
import SwiftUI
@testable import CopemaneCore
import Testing
@testable import Copemane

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

  @Test(arguments: [false, true])
  func aFailedAutomaticBackupIsShownUntilTheScreenIsReopenedAfterASuccess(hasBackups: Bool) throws {
    // 控えの日付の調べ先の差し替え
    UserDefaults.standard.register(defaults: ["dataFolder": FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path])
    let status = BackupStatus()
    let backups = hasBackups ? [URL(filePath: "/nonexistent/copemane-2026-01-02.json")] : []
    let actions = SettingsActions(
      importFromMaccy: {}, backups: { backups }, restore: { _ in }, showFiles: {}, backupFailed: { status.failed })
    let controller = SettingsWindowController(settings: settings(), actions: actions)
    let window = try #require(controller.window)
    // SwiftUI の Text は、アクセシビリティを使うアプリがあるときだけ読み取れる。
    let wasEnhanced = isEnhancedUserInterface()
    try setEnhancedUserInterface(true)
    defer { try? setEnhancedUserInterface(wasEnhanced) }
    let message = backupFailedMessage

    for failed in [true, false] {
      status.failed = failed
      controller.open { _ in }
      wait()
      let shown = spokenTexts(try #require(window.contentView))
      // spokenTexts が SwiftUI の Text を拾えないと「文が無い」が素通りするため、先に確かめる。
      if !hasBackups { try #require(shown.contains(L10n.text("settings.backup.none"))) }
      try #require(shown.contains(L10n.text("settings.universal")))
      #expect(shown.contains(message) == failed, "失敗: \(failed)")
      window.close()
      wait()
    }
  }

  @Test func theDataBeforeTheRestoreIsListedWhileTheScreenStaysOpen() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    var files = [folder.appending(path: "copemane-2026-01-02.json")]
    let actions = SettingsActions(
      importFromMaccy: {}, backups: { files }, restore: { _ in files.append(folder.appending(path: "before-restore.json")) }, showFiles: {})
    let controller = SettingsWindowController(settings: settings(), actions: actions)
    controller.open { _ in }
    let window = try #require(controller.window)
    defer { window.close() }
    wait()
    func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    func menu() throws -> SettingsMenuButton {
      try #require(descendants(window.contentView!).lazy.compactMap { $0 as? SettingsMenuButton }.first { $0.pullsDown })
    }
    let count = try menu().numberOfItems
    try menu().menu?.performActionForItem(at: 1)
    wait()
    #expect(try menu().numberOfItems == count + 1)
  }

  @Test func theBackupFailureMessageFollowsTheStatusWhileTheScreenStaysOpen() throws {
    let status = BackupStatus()
    let actions = SettingsActions(importFromMaccy: {}, backups: { [] }, restore: { _ in }, showFiles: {}, backupFailed: { status.failed })
    let controller = SettingsWindowController(settings: settings(), actions: actions)
    let window = try #require(controller.window)
    let wasEnhanced = isEnhancedUserInterface()
    try setEnhancedUserInterface(true)
    defer { try? setEnhancedUserInterface(wasEnhanced) }
    controller.open { _ in }
    defer { window.close() }

    for failed in [false, true, false] {
      status.failed = failed
      wait()
      let shown = spokenTexts(try #require(window.contentView))
      try #require(shown.contains(L10n.text("settings.universal")))
      #expect(shown.contains(backupFailedMessage) == failed, "失敗: \(failed)")
    }
  }

  private var backupFailedMessage: String {
    L10n.text("settings.backup.none") == "バックアップはまだありません"
      ? "自動バックアップを作成できませんでした。Mac の空き容量と、保存場所のアクセス権を確認してください"
      : "Could not back up automatically. Check free disk space and permissions for the data folder"
  }

  /// AXEnhancedUserInterface は、支援アプリが画面の詳しい情報を求めるときの切り替え。
  private func isEnhancedUserInterface() -> Bool {
    let selector = NSSelectorFromString("accessibilityAttributeValue:")
    guard NSApplication.shared.responds(to: selector) else { return false }
    return NSApplication.shared.perform(selector, with: "AXEnhancedUserInterface" as NSString)?.takeUnretainedValue() as? Bool ?? false
  }

  /// テストのプロセスの AXEnhancedUserInterface だけを切り替える。Mac の設定は変わらない。
  private func setEnhancedUserInterface(_ isOn: Bool) throws {
    let selector = NSSelectorFromString("accessibilitySetValue:forAttribute:")
    try #require(NSApplication.shared.responds(to: selector), "AXEnhancedUserInterface を切り替えられない")
    _ = NSApplication.shared.perform(selector, with: isOn as NSNumber, with: "AXEnhancedUserInterface" as NSString)
  }

  /// 画面の中の、読み上げられる文
  ///
  /// SwiftUI の要素は NSAccessibilityProtocol に準拠しないため、セレクタで読む。
  private func spokenTexts(_ element: Any) -> [String] {
    guard let element = element as? NSObject else { return [] }
    func value(_ name: String) -> Any? {
      let selector = NSSelectorFromString(name)
      return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
    }
    let own = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { value($0) as? String }
    return own + (value("accessibilityChildren") as? [Any] ?? []).flatMap(spokenTexts)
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
