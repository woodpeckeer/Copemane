import Foundation

/// 値をメモリにだけ持ち、設定ファイルを残さない UserDefaults。
final class MemoryDefaults: UserDefaults {
  private var values: [String: Any] = [:]

  override func object(forKey key: String) -> Any? { values[key] }
  override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
  override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
  override func set(_ value: Any?, forKey key: String) { values[key] = value }
  override func set(_ value: Int, forKey key: String) { values[key] = value }
  override func set(_ value: Bool, forKey key: String) { values[key] = value }
}
