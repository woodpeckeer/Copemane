import Foundation

/// 同じ保存データを使うアプリが、1 つだけ動くようにする。
final class InstanceLock {
  private let descriptor: Int32

  /// 先に動いているアプリがあれば nil を返す。
  init?(folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    descriptor = open(folder.appending(path: "lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      Darwin.close(descriptor)
      return nil
    }
  }

  deinit { Darwin.close(descriptor) }
}
