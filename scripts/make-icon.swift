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
  for row in 0..<3 {
    let y = 230 + CGFloat(row) * 200
    NSColor.white.withAlphaComponent(row == 1 ? 1 : 0.82).setFill()
    box(row == 1 ? 210 : 250, y, row == 1 ? 604 : 524, 164, 36).fill()
    NSColor(red: 0.20, green: 0.36, blue: 0.86, alpha: 1).setFill()
    box(432, y + 66, 160, 32, 16).fill()
  }
  return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
  try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
  try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
