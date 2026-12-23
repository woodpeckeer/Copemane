import Foundation

/// 強制終了で消せずに残った、作業用の写しを片付ける。
public enum Leftovers {
  static let importPrefix = "hikidashi-import-"
  static let restorePrefix = "restoring-"

  public static func remove(dataFolder: URL, temporaryFolder: URL = FileManager.default.temporaryDirectory) {
    remove(prefix: restorePrefix, in: dataFolder)
    remove(prefix: importPrefix, in: temporaryFolder)
  }

  private static func remove(prefix: String, in folder: URL) {
    let files = FileManager.default
    let names = (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
    for name in names where name.hasPrefix(prefix) { try? files.removeItem(at: folder.appending(path: name)) }
  }
}
