import Foundation
import HikidashiCore

/// 保存データと控えの場所。
struct DataFiles {
  let folder: URL

  /// 起動の引数 `-dataFolder <パス>` で、試験用の場所に変えられる。
  init(defaults: UserDefaults = .standard) {
    folder = defaults.string(forKey: "dataFolder").map { URL(filePath: $0) }
      ?? URL.applicationSupportDirectory.appending(path: "Hikidashi")
  }

  var database: URL { folder.appending(path: "hikidashi.sqlite") }
  var backup: Backup { Backup(directory: folder.appending(path: "Backups")) }

  /// 控えのファイル名から、画面に出す日付を作る。
  func date(of backup: URL) -> String {
    if backup == self.backup.beforeRestore { return L10n.text("restore.before") }
    let day = backup.deletingPathExtension().lastPathComponent.replacing("hikidashi-", with: "")
    guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return day }
    var style = Date.FormatStyle(date: .long, time: .omitted)
    style.timeZone = .gmt
    return date.formatted(style)
  }
}
