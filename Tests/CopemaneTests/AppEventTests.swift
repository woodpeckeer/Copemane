import Foundation
import Testing

/// アプリのイベントを使うテストの直列実行
///
/// ショートカットの欄は、ほかのテストのクリックでも記録をやめる。
@Suite(.serialized, MainRunLoopKeeper()) enum AppEventTests {}

/// メインのランループの再開
///
/// 一番外側のランループが止まると、テストは成功の扱いで途中終了する。
struct MainRunLoopKeeper: SuiteTrait, TestScoping {
  func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
    await MainActor.run { restartWhenStopped(depth: 0) }
    try await function()
  }
}

/// - Parameter depth: 一番外側のランループの中で動いているランループの数
@MainActor
private func restartWhenStopped(depth: Int) {
  var depth = depth
  let activities = CFRunLoopActivity([.entry, .exit]).rawValue
  let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { observer, activity in
    if activity == .entry { return depth += 1 }
    if depth > 0 { return depth -= 1 }
    // 呼び出し中の observer は、内側のループで呼ばれない
    CFRunLoopObserverInvalidate(observer)
    // 直後の CFRunLoopRun の開始で 0 になる
    MainActor.assumeIsolated { restartWhenStopped(depth: -1) }
    CFRunLoopRun()
  }
  CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
}
