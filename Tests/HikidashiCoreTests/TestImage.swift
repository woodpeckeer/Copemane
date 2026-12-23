import CoreGraphics
import Foundation
import ImageIO
@testable import HikidashiCore

/// 試験用の画像を作る。
enum TestImage {
  static func data(width: Int, height: Int, type: String = "public.png", dpi: Double = 72, red: CGFloat = 0.8, orientation: Int = 1) -> Data {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: red, green: 0.2, blue: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
    let properties = [
      kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi, kCGImagePropertyOrientation: orientation,
    ] as [CFString: Any] as CFDictionary
    CGImageDestinationAddImage(destination, context.makeImage()!, properties)
    CGImageDestinationFinalize(destination)
    return data as Data
  }

  static func content(width: Int, height: Int = 20, red: CGFloat = 0.8) -> ImageContent {
    ImageContent(data(width: width, height: height, red: red))!
  }
}
