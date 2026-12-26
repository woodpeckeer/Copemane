import Foundation

/// システム設定の「プライバシーとセキュリティ」の中の画面。
enum PrivacyPane {
  case pasteboard, filesAndFolders

  var url: URL? {
    let anchor = switch self {
    case .pasteboard: "Privacy_Pasteboard"
    // 名前は AppContainer だが、開くのは「ファイルとフォルダ」の画面
    case .filesAndFolders: "Privacy_AppContainer"
    }
    return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")
  }
}
