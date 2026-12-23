import Foundation

/// 画面の文言を、表示の言語に合わせて返す。
enum L10n {
  static func text(_ key: String, _ args: CVarArg...) -> String {
    let format = Bundle.module.localizedString(forKey: key, value: key, table: nil)
    return args.isEmpty ? format : String(format: format, arguments: args)
  }
}
