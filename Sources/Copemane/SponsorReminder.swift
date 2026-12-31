import Foundation

/// 寄付のお願いを次に表示する時期の記録
@MainActor
final class SponsorReminder {
  private enum Key {
    static let copyCount = "sponsorCopyCount", nextDate = "sponsorNextDate", neverAsks = "sponsorNeverAsks"
  }

  static let copiesBeforeFirstAsk = 30
  static let timeUntilNextAsk: TimeInterval = 90 * 24 * 60 * 60

  private let defaults: UserDefaults

  init(defaults: UserDefaults) { self.defaults = defaults }

  private var copyCount: Int { defaults.object(forKey: Key.copyCount) as? Int ?? 0 }

  func countCopy() {
    if copyCount < Self.copiesBeforeFirstAsk { defaults.set(copyCount + 1, forKey: Key.copyCount) }
  }

  func canAsk(at now: Date) -> Bool {
    guard !defaults.bool(forKey: Key.neverAsks), copyCount >= Self.copiesBeforeFirstAsk else { return false }
    guard let next = defaults.object(forKey: Key.nextDate) as? Date else { return true }
    return now >= next
  }

  func askAgainLater(after now: Date) { defaults.set(now + Self.timeUntilNextAsk as Any, forKey: Key.nextDate) }

  func neverAskAgain() { defaults.set(true, forKey: Key.neverAsks) }
}
