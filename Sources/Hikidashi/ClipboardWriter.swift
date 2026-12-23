import AppKit

@MainActor
struct ClipboardWriter {
  /// 自分で載せた中身に付ける印。監視が履歴に載せないようにする。
  static let ownType = NSPasteboard.PasteboardType("io.github.woodpeckeer.hikidashi.own")

  func write(_ text: String, to pasteboard: NSPasteboard) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
    pasteboard.setString("", forType: Self.ownType)
  }

  /// TIFF は、求められたときに macOS が PNG から作る。
  func write(png: Data, to pasteboard: NSPasteboard) {
    pasteboard.clearContents()
    pasteboard.setData(png, forType: .png)
    pasteboard.setString("", forType: Self.ownType)
  }
}
