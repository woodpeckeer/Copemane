import AppKit

// アプリのアイコンを描く。使い方: swift scripts/make-icon.swift <書き出す .iconset のフォルダ>
let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  let unit = CGFloat(pixels) / 1024
  func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(
      roundedRect: NSRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit),
      xRadius: radius * unit, yRadius: radius * unit)
  }
  NSGradient(starting: NSColor(red: 0.36, green: 0.56, blue: 0.98, alpha: 1), ending: NSColor(red: 0.16, green: 0.30, blue: 0.80, alpha: 1))!
    .draw(in: box(100, 100, 824, 824, 185), angle: -90)
  let blue = NSColor(red: 0.20, green: 0.36, blue: 0.86, alpha: 1)
  let yellow = NSColor(red: 1.0, green: 0.78, blue: 0.30, alpha: 1)
  let pale = NSColor.white.withAlphaComponent(0.65)
  func fill(_ color: NSColor, _ paths: NSBezierPath...) {
    color.setFill()
    let shape = NSBezierPath()
    paths.forEach(shape.append)
    shape.fill()
  }

  if pixels <= 32 {
    // 小さい寸法用の絵。16 px の 1 画素にあたる 64 の倍数に揃え、にじみを防ぐ。
    fill(pale, box(256, 704, 512, 64, 0), box(320, 768, 192, 64, 0))
    fill(yellow, box(256, 512, 512, 192, 0), box(512, 704, 192, 64, 0))
    fill(.white, box(192, 192, 640, 320, 0))
    fill(blue, box(384, 320, 256, 64, 0))
  } else {
    // 奥の札、手前の札、引き出しの板、取っ手
    fill(pale, box(256, 440, 512, 300, 32), box(284, 680, 200, 114, 32))
    fill(yellow, box(232, 440, 560, 220, 32), box(520, 600, 200, 110, 32))
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
    shadow.shadowOffset = NSSize(width: 0, height: -20 * unit)
    shadow.shadowBlurRadius = 40 * unit
    shadow.set()
    fill(.white, box(192, 222, 640, 310, 56))
    NSGraphicsContext.restoreGraphicsState()
    fill(blue, box(402, 351, 220, 52, 26))
  }
  return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
  try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
  try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
