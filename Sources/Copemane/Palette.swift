import AppKit

/// 窓の役割ごとの色。明暗の両方の値を持つ。
struct Palette {
  /// 一覧 1 つ分の色。strong は操作中の一覧の選択。
  struct Rows {
    let text, secondaryText, icon: NSColor
    let strongBackground, strongText, strongSecondaryText: NSColor
    let weakBackground, weakText, weakMark: NSColor
  }

  let items, sidebar: Rows
  let windowBackground, sidebarBackground, contentBackground, pickerBackground, fieldBackground: NSColor
  let heading, separator, cursorFrame, focusRing, fieldBorder, pickerBorder: NSColor
  let error, warning: NSColor

  /// アイコンに描いた引き出しに寄せた色
  static let drawer = Palette(
    items: Rows(
      text: color(0x2E170E, 0xF6ECD4), secondaryText: color(0x6B5244, 0xC2AC90), icon: color(0x2E170E, 0xF6ECD4),
      strongBackground: color(0x7C2F16, 0xE0AC45), strongText: color(0xFFF6E4, 0x2E170E), strongSecondaryText: color(0xF6DEC4, 0x4A2C14),
      weakBackground: color(0xEEDDBB, 0x49301F), weakText: color(0x2E170E, 0xF6ECD4), weakMark: color(0x7C2F16, 0xE0AC45)
    ),
    sidebar: Rows(
      text: color(0xFBF1DC, 0xF6ECD4), secondaryText: color(0xEBC9A8, 0xDDB99B), icon: color(0xF0C266, 0xE0AC45),
      strongBackground: color(0xF6ECD4, 0xF0DFBC), strongText: color(0x2E170E, 0x2E170E), strongSecondaryText: color(0x2E170E, 0x2E170E),
      weakBackground: color(0xDCAF87, 0x9A5434), weakText: color(0x2E170E, 0xFFF8EC), weakMark: color(0xDCAF87, 0xF0DFBC)
    ),
    windowBackground: color(0xF6ECD4, 0x2A1A12), sidebarBackground: color(0x7C2F16, 0x58210F), contentBackground: color(0xFFFBF2, 0x1D120D),
    pickerBackground: color(0xFFFBF2, 0x2E1D14), fieldBackground: color(0xFFFBF2, 0x170E0A),
    heading: color(0x7C2F16, 0xE0AC45), separator: color(0xE6D6B4, 0x3F2B1F), cursorFrame: color(0xA8481F, 0xE0AC45),
    focusRing: color(0xB4532A, 0xE0AC45), fieldBorder: color(0xD2BC90, 0x5A4030), pickerBorder: color(0xC9AF7E, 0x6A4A36),
    error: color(0xA60D35, 0xFF8AA5), warning: color(0x8A5A00, 0xE0AC45)
  )

  private static func color(_ light: Int, _ dark: Int) -> NSColor {
    let colors = [light, dark].map { hex in
      NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    return NSColor(name: nil) { $0.isDark ? colors[1] : colors[0] }
  }
}

extension Palette.Rows {
  func text(_ selection: RowSelection) -> NSColor {
    switch selection {
    case .none: text
    case .weak: weakText
    case .strong: strongText
    }
  }

  func secondaryText(_ selection: RowSelection) -> NSColor {
    switch selection {
    case .none: secondaryText
    case .weak: weakText
    case .strong: strongSecondaryText
    }
  }

  func icon(_ selection: RowSelection) -> NSColor { selection == .none ? icon : text(selection) }
}

extension NSAppearance {
  var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
