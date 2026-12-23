import AppKit
import HikidashiCore
import os

/// コピーを検知して、履歴に載せる。
@MainActor
final class ClipboardMonitor {
  private static let interval: TimeInterval = 0.5
  private static let log = Logger(subsystem: "io.github.woodpeckeer.Hikidashi", category: "clipboard")

  var onChange: (() -> Void)?

  private let pasteboard: NSPasteboard
  private let recorder: HistoryRecorder
  private let rules: () -> RecordingRules
  private let frontmostApp: () -> String?
  private var lastChangeCount: Int
  private var timer: Timer?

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
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  func check() {
    guard pasteboard.changeCount != lastChangeCount else { return }
    lastChangeCount = pasteboard.changeCount
    guard canRead else { return }

    // 記録しないと分かるものは、中身を読まない。
    let types = Set((pasteboard.types ?? []).map(\.rawValue))
    let source = frontmostApp()
    guard !types.contains(ClipboardWriter.ownType.rawValue),
      recorder.shouldRead(types: types, sourceBundleID: source, rules: rules())
    else { return }
    let text = pasteboard.string(forType: .string) ?? ""
    let hasText = !text.allSatisfy(\.isWhitespace)
    let image = hasText ? nil : imageData()
    // 途中で入れ替わった中身は、次の回に種類から調べ直す。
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
