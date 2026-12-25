import Foundation

extension Store {
  public func close() throws { try queue.close() }

  /// 控えを順に試し、最初に読めたものを使う。
  public static func replacingBrokenFile(at path: String, withFirstReadableOf backups: [URL], now: Date) throws -> (store: Store, backup: URL, missingImages: Int) {
    var failure: any Error = CocoaError(.fileNoSuchFile)
    for backup in backups {
      do {
        let (store, missingImages) = try replacingBrokenFile(at: path, with: backup, now: now)
        return (store, backup, missingImages)
      } catch {
        failure = error
      }
    }
    throw failure
  }

  /// 開けない保存データを別の名前で残し、控えから作ったデータに入れ替える。
  public static func replacingBrokenFile(at path: String, with backup: URL, now: Date) throws -> (store: Store, missingImages: Int) {
    let files = FileManager.default
    let original = URL(filePath: path)
    let folder = original.deletingLastPathComponent()

    // 控えを読めないときに元の状態を保つため、別の場所で作り終えてから入れ替える。
    let workFolder = folder.appending(path: "\(Leftovers.restorePrefix)\(UUID().uuidString)")
    defer { try? files.removeItem(at: workFolder) }
    let restored = workFolder.appending(path: original.lastPathComponent)
    let store = try Store(path: restored.path)
    let missingImages = try Backup(directory: folder).restore(backup, into: store)
    try store.close()

    let stamp = Int(now.timeIntervalSince1970)
    for suffix in ["", "-journal", "-wal", "-shm"] where files.fileExists(atPath: path + suffix) {
      try files.moveItem(atPath: path + suffix, toPath: "\(path).broken-\(stamp)\(suffix)")
    }
    try files.moveItem(at: restored, to: original)
    return (try Store(path: path), missingImages)
  }
}
