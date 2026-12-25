import Foundation
import CopemaneCore
import Observation

/// 記録と窓の見た目の設定。変えた時点で保存する。
@MainActor
@Observable
final class AppSettings {
  private enum Key {
    static let limit = "historyLimit", imageMegabytes = "historyImageMegabytes", ignoredApps = "ignoredApps"
    static let universalClipboard = "recordsUniversalClipboard", paused = "isPaused"
    static let theme = "windowTheme", brightness = "windowBrightness"
  }

  private static let megabyte = 1_000_000
  /// 下限は、残せる最大の画像 1 枚分
  private static let imageMegabytesRange = ImageContent.maxByteCount / megabyte...1_000_000

  @ObservationIgnored var onChange: () -> Void = {}
  @ObservationIgnored var onStyleChange: (WindowStyle) -> Void = { _ in }
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let recorder: HistoryRecorder

  private var storedRules: RecordingRules
  var rules: RecordingRules {
    get { storedRules }
    set {
      let old = storedRules
      storedRules = newValue
      storedRules.limit = max(newValue.limit, 1)
      storedRules.imageBytes = Self.imageBytes(megabytes: newValue.imageBytes / Self.megabyte)
      save()
      if storedRules.limit < old.limit { try? recorder.trim(to: storedRules.limit) }
      if storedRules.imageBytes < old.imageBytes { try? recorder.trimImages(to: storedRules.imageBytes) }
      onChange()
    }
  }

  var style: WindowStyle {
    didSet {
      guard style != oldValue else { return }
      defaults.set(style.theme.rawValue, forKey: Key.theme)
      defaults.set(style.brightness.rawValue, forKey: Key.brightness)
      onStyleChange(style)
    }
  }

  var imageMegabytes: Int {
    get { rules.imageBytes / Self.megabyte }
    set { rules.imageBytes = Self.imageBytes(megabytes: newValue) }
  }

  init(defaults: UserDefaults, recorder: HistoryRecorder) {
    self.defaults = defaults
    self.recorder = recorder
    let initial = RecordingRules()
    storedRules = RecordingRules(
      limit: max(defaults.object(forKey: Key.limit) as? Int ?? initial.limit, 1),
      imageBytes: (defaults.object(forKey: Key.imageMegabytes) as? Int).map(Self.imageBytes(megabytes:)) ?? initial.imageBytes,
      ignoredApps: Set(defaults.stringArray(forKey: Key.ignoredApps) ?? []),
      recordsUniversalClipboard: defaults.object(forKey: Key.universalClipboard) as? Bool ?? initial.recordsUniversalClipboard,
      isPaused: defaults.bool(forKey: Key.paused)
    )
    style = WindowStyle(
      theme: (defaults.object(forKey: Key.theme) as? String).flatMap(WindowStyle.Theme.init) ?? .simple,
      brightness: (defaults.object(forKey: Key.brightness) as? String).flatMap(WindowStyle.Brightness.init) ?? .system
    )
  }

  private static func imageBytes(megabytes: Int) -> Int {
    min(max(megabytes, imageMegabytesRange.lowerBound), imageMegabytesRange.upperBound) * megabyte
  }

  private func save() {
    defaults.set(storedRules.limit, forKey: Key.limit)
    defaults.set(imageMegabytes, forKey: Key.imageMegabytes)
    defaults.set(storedRules.ignoredApps.sorted(), forKey: Key.ignoredApps)
    defaults.set(storedRules.recordsUniversalClipboard, forKey: Key.universalClipboard)
    defaults.set(storedRules.isPaused, forKey: Key.paused)
  }
}
