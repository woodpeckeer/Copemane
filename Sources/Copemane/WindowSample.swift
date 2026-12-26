import AppKit

/// 配色を見せる、ウインドウの縮図
enum WindowSample {
  static let size = NSSize(width: 76, height: 50)

  /// 明るさが nil のときは、描く先の明るさ
  static func image(_ palette: Palette?, _ appearance: NSAppearance?) -> NSImage {
    let image = NSImage(size: size, flipped: true) { _ in
      let colors = palette.map(Colors.init) ?? .system
      (appearance ?? .currentDrawing()).performAsCurrentDrawingAppearance { draw(colors) }
      return true
    }
    image.cacheMode = .never
    return image
  }

  private struct Colors {
    let window, field, fieldBorder, separator: NSColor
    let sidebar, sidebarText, sidebarSelection, sidebarSelectedText: NSColor
    let content, text, secondaryText, selection, selectedText: NSColor

    init(_ palette: Palette) {
      window = palette.windowBackground
      field = palette.fieldBackground
      fieldBorder = palette.fieldBorder
      separator = palette.separator
      sidebar = palette.sidebarBackground
      sidebarText = palette.sidebar.text
      sidebarSelection = palette.sidebar.weakBackground
      sidebarSelectedText = palette.sidebar.weakText
      content = palette.contentBackground
      text = palette.items.text
      secondaryText = palette.items.secondaryText
      selection = palette.items.strongBackground
      selectedText = palette.items.strongText
    }

    private init() {
      window = .windowBackgroundColor
      field = .textBackgroundColor
      fieldBorder = .separatorColor
      separator = .separatorColor
      // 半透明の左の一覧に近い灰色
      sidebar = NSColor(name: nil) {
        let value: CGFloat = ($0.isDark ? 40 : 240) / 255
        return NSColor(srgbRed: value, green: value, blue: value, alpha: 1)
      }
      sidebarText = .secondaryLabelColor
      sidebarSelection = .unemphasizedSelectedContentBackgroundColor
      sidebarSelectedText = .secondaryLabelColor
      content = .controlBackgroundColor
      text = .labelColor
      secondaryText = .secondaryLabelColor
      selection = .selectedContentBackgroundColor
      selectedText = .alternateSelectedControlTextColor
    }

    static let system = Colors()
  }

  private static func draw(_ colors: Colors) {
    func fill(_ color: NSColor, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat = 0) {
      color.setFill()
      NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius).fill()
    }
    NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 5, yRadius: 5).addClip()
    fill(colors.window, 0, 0, 76, 50)

    // 検索欄と並び順
    fill(colors.fieldBorder, 4, 2.5, 55, 6, radius: 3)
    fill(colors.field, 4.5, 3, 54, 5, radius: 2.5)
    fill(colors.fieldBorder, 62, 3, 10, 5, radius: 1.5)
    fill(colors.separator, 0, 11, 76, 0.5)

    // 左の一覧
    fill(colors.sidebar, 0, 11.5, 20, 31.5)
    fill(colors.sidebarSelection, 2, 14, 16, 6, radius: 2)
    fill(colors.sidebarSelectedText, 4, 16, 9, 2, radius: 1)
    for y in [23.0, 29] { fill(colors.sidebarText, 4, y, 11, 2, radius: 1) }

    // 項目の一覧
    fill(colors.content, 20, 11.5, 56, 31.5)
    fill(colors.selection, 20, 19.5, 56, 7)
    for (y, isSelected) in [(15.0, false), (22, true), (29, false), (36, false)] {
      fill(isSelected ? colors.selectedText : colors.text, 24, y, 12, 2.5, radius: 1)
      fill(isSelected ? colors.selectedText : colors.secondaryText, 42, y, isSelected ? 24 : 27, 2.5, radius: 1)
    }

    // キー操作の説明
    fill(colors.separator, 0, 43, 76, 0.5)
    fill(colors.secondaryText, 4, 45.5, 14, 2, radius: 1)
    fill(colors.secondaryText, 62, 45.5, 10, 2, radius: 1)
  }
}
