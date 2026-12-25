import AppKit

/// 窓の見た目の設定
struct WindowStyle: Equatable {
  enum Theme: String, CaseIterable { case simple, drawer }
  enum Brightness: String, CaseIterable { case system, light, dark }

  var theme = Theme.simple
  var brightness = Brightness.system

  /// nil は macOS の標準の色
  var palette: Palette? { theme == .drawer ? .drawer : nil }

  /// nil は Mac の設定
  var appearance: NSAppearance? {
    switch brightness {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }
}
