import Foundation

/// システム設定の「プライバシーとセキュリティ」の中の画面。
enum PrivacyPane {
  case pasteboard, filesAndFolders

  var url: URL? { nil }
}
