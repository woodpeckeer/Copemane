import AppKit

/// 窓の見た目の設定
struct WindowStyle: Equatable {
  enum Theme: String, CaseIterable { case simple, drawer }
  enum Brightness: String, CaseIterable { case system, light, dark }

  var theme = Theme.simple
  var brightness = Brightness.system

  /// nil なら macOS の標準の色を使う。
  var palette: Palette? { theme == .drawer ? .drawer : nil }

  /// nil なら Mac の設定に合わせる。
  var appearance: NSAppearance? {
    switch brightness {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}
