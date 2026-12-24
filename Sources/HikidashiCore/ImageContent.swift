import Foundation
import ImageIO

/// 画像の大きさ。一覧では画像のデータを持たない。
public struct ItemImage: Equatable, Sendable {
  public let width: Int
  public let height: Int
  public let byteCount: Int
  var content: ImageContent?

  public init(width: Int, height: Int, byteCount: Int) {
    self.width = width
    self.height = height
    self.byteCount = byteCount
  }

  public var sizeText: String { "\(width) × \(height)" }
  public var byteText: String { byteCount.formatted(.byteCount(style: .file)) }
}

/// PNG にそろえた画像と、一覧に出す小さな画像。
public struct ImageContent: Equatable, Sendable {
  public static let maxByteCount = 10_000_000
  /// 一覧に出す画像の、長い辺の画素数
  static let thumbnailLength = 240
  private static let pngType = "public.png"

  public let png: Data
  public let thumbnail: Data
  public let width: Int
  public let height: Int

  /// 画像として読めないか、PNG で上限を超えれば nil。
  public init?(_ data: Data, maxByteCount: Int = Self.maxByteCount) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let png = CGImageSourceGetType(source) as String? == Self.pngType ? data : Self.png(from: source),
      png.count <= maxByteCount,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
      let thumbnail = Self.thumbnail(of: source)
    else { return nil }
    // 横に倒して保存された画像は、見える向きの縦横にする。
    let isRotated = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
    self.init(png: png, thumbnail: thumbnail, width: isRotated ? height : width, height: isRotated ? width : height)
  }

  init(png: Data, thumbnail: Data, width: Int, height: Int) {
    self.png = png
    self.thumbnail = thumbnail
    self.width = width
    self.height = height
  }

  private static func png(from source: CGImageSource) -> Data? {
    encode { CGImageDestinationAddImageFromSource($0, source, 0, nil) }
  }

  private static func thumbnail(of source: CGImageSource) -> Data? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: thumbnailLength,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return encode { CGImageDestinationAddImage($0, image, nil) }
  }

  private static func encode(_ add: (CGImageDestination) -> Void) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, pngType as CFString, 1, nil) else { return nil }
    add(destination)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
