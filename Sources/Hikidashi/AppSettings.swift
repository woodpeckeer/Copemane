import Foundation
import HikidashiCore
import Observation

/// 記録の設定。変えた時点で保存する。
@MainActor
@Observable
final class AppSettings {
  private enum Key {
    static let limit = "historyLimit", imageMegabytes = "historyImageMegabytes", ignoredApps = "ignoredApps"
    static let universalClipboard = "recordsUniversalClipboard", paused = "isPaused"
  }

  /// 1 枚の上限と同じ大きさ。これより小さいと、残らない画像が出る。
  private static let minimumImageBytes = ImageContent.maxByteCount
  private static let megabyte = 1_000_000

  @ObservationIgnored var onChange: () -> Void = {}
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let recorder: HistoryRecorder

  private var storedRules: RecordingRules
  var rules: RecordingRules {
    get { storedRules }
    set {
      let old = storedRules
      storedRules = newValue
      storedRules.limit = max(newValue.limit, 1)
      storedRules.imageBytes = max(newValue.imageBytes, Self.minimumImageBytes)
      save()
      if storedRules.limit < old.limit { try? recorder.trim(to: storedRules.limit) }
      if storedRules.imageBytes < old.imageBytes { try? recorder.trimImages(to: storedRules.imageBytes) }
      onChange()
    }
  }

  var imageMegabytes: Int {
    get { rules.imageBytes / Self.megabyte }
    set { rules.imageBytes = min(newValue, 1_000_000) * Self.megabyte }
  }

  init(defaults: UserDefaults, recorder: HistoryRecorder) {
    self.defaults = defaults
    self.recorder = recorder
    let initial = RecordingRules()
    storedRules = RecordingRules(
      limit: max(defaults.object(forKey: Key.limit) as? Int ?? initial.limit, 1),
      imageBytes: (defaults.object(forKey: Key.imageMegabytes) as? Int).map { $0 * Self.megabyte } ?? initial.imageBytes,
      ignoredApps: Set(defaults.stringArray(forKey: Key.ignoredApps) ?? []),
      recordsUniversalClipboard: defaults.object(forKey: Key.universalClipboard) as? Bool ?? initial.recordsUniversalClipboard,
      isPaused: defaults.bool(forKey: Key.paused)
    )
  }

  private func save() {
    defaults.set(storedRules.limit, forKey: Key.limit)
    defaults.set(imageMegabytes, forKey: Key.imageMegabytes)
    defaults.set(storedRules.ignoredApps.sorted(), forKey: Key.ignoredApps)
    defaults.set(storedRules.recordsUniversalClipboard, forKey: Key.universalClipboard)
    defaults.set(storedRules.isPaused, forKey: Key.paused)
  }
}
