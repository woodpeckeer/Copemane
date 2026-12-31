import AppKit
import CopemaneCore
import os

/// コピーを検知して、履歴に載せる。
@MainActor
final class ClipboardMonitor {
  private static let interval: TimeInterval = 0.5
  private static let log = Logger(subsystem: "io.github.woodpeckeer.Copemane", category: "clipboard")

  var onChange: (() -> Void)?

  private let pasteboard: NSPasteboard
  private let recorder: HistoryRecorder
  private let rules: () -> RecordingRules
  private let frontmostApp: () -> String?
  private var lastChangeCount: Int
  private var timer: Timer?
  private var appSwitchObserver: (any NSObjectProtocol)?

  init(pasteboard: NSPasteboard, recorder: HistoryRecorder, rules: @escaping () -> RecordingRules, frontmostApp: @escaping () -> String?) {
    self.pasteboard = pasteboard
    self.recorder = recorder
    self.rules = rules
    self.frontmostApp = frontmostApp
    lastChangeCount = pasteboard.changeCount
  }

  /// 読んでよいか。許可がまだ決まっていないときも読み、macOS に確認を出させる。
  var canRead: Bool {
    pasteboard.accessBehavior == .alwaysAllow || pasteboard.accessBehavior == .default
  }

  func start() {
    let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.check() }
    }
    timer.tolerance = Self.interval / 5
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer

    // 確認の間隔より早く切り替えても、記録しないアプリでのコピーを見逃さない。
    appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] notification in
      let previousApp = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
      MainActor.assumeIsolated { self?.check(previousApp: previousApp) }
    }
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
    appSwitchObserver = nil
  }

  /// 切り替えの前後のどちらでコピーしたかは区別できないため、どちらかが記録しないアプリなら記録しない。
  func check(previousApp: String? = nil) {
    guard pasteboard.changeCount != lastChangeCount else { return }
    lastChangeCount = pasteboard.changeCount
    guard canRead else { return }

    // 記録しないと分かるものは、中身を読まない。
    let types = Set((pasteboard.types ?? []).map(\.rawValue))
    let source = frontmostApp()
    guard !types.contains(ClipboardWriter.ownType.rawValue),
      [source, previousApp].allSatisfy({ recorder.shouldRead(types: types, sourceBundleID: $0, rules: rules()) })
    else { return }
    let text = pasteboard.string(forType: .string) ?? ""
    let hasText = !text.allSatisfy(\.isWhitespace)
    let image = hasText ? nil : imageData()
    // 読む間に別のコピーがあれば、次の検知で読み直す。
    guard pasteboard.changeCount == lastChangeCount else { return }

    do {
      let result: RecordResult
      if hasText {
        result = try recorder.record(CopiedText(text: text, types: types, sourceBundleID: source), rules: rules(), now: .now)
      } else if let content = image.flatMap({ ImageContent($0) }) {
        result = try recorder.record(content, types: types, sourceBundleID: source, rules: rules(), now: .now)
      } else {
        return
      }
      if result != .skipped { onChange?() }
    } catch {
      Self.log.error("履歴を保存できない: \(String(describing: type(of: error)), privacy: .public)")
    }
  }

  /// ファイルのコピーに付く画像はアイコンなので、読まない。
  private func imageData() -> Data? {
    guard pasteboard.availableType(from: [.fileURL]) == nil else { return nil }
    return pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
  }
}
