import Foundation
import HikidashiCore
import Observation

/// 設定画面で変える値。変えた時点で保存する。
@MainActor
@Observable
final class AppSettings {
  private enum Key {
    static let limit = "historyLimit", ignoredApps = "ignoredApps"
    static let universalClipboard = "recordsUniversalClipboard", paused = "isPaused"
  }

  @ObservationIgnored var onChange: () -> Void = {}
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let recorder: HistoryRecorder

  private var storedRules: RecordingRules
  var rules: RecordingRules {
    get { storedRules }
    set {
      let oldLimit = storedRules.limit
      storedRules = newValue
      storedRules.limit = max(newValue.limit, 1)
      save()
      if storedRules.limit < oldLimit { try? recorder.trim(to: storedRules.limit) }
      onChange()
    }
  }

  init(defaults: UserDefaults, recorder: HistoryRecorder) {
    self.defaults = defaults
    self.recorder = recorder
    let initial = RecordingRules()
    storedRules = RecordingRules(
      limit: max(defaults.object(forKey: Key.limit) as? Int ?? initial.limit, 1),
      ignoredApps: Set(defaults.stringArray(forKey: Key.ignoredApps) ?? []),
      recordsUniversalClipboard: defaults.object(forKey: Key.universalClipboard) as? Bool ?? initial.recordsUniversalClipboard,
      isPaused: defaults.bool(forKey: Key.paused)
    )
  }

  private func save() {
    defaults.set(storedRules.limit, forKey: Key.limit)
    defaults.set(storedRules.ignoredApps.sorted(), forKey: Key.ignoredApps)
    defaults.set(storedRules.recordsUniversalClipboard, forKey: Key.universalClipboard)
    defaults.set(storedRules.isPaused, forKey: Key.paused)
  }
}
