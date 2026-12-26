import Foundation
import Testing

/// 記録中の欄は、ほかのテストのクリックで記録をやめる
@Suite(.serialized, MainRunLoopKeeper()) enum AppEventTests {}

/// 外側のループが止まると、テストが成功扱いで途中終了する
struct MainRunLoopKeeper: SuiteTrait, TestScoping {
  func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
    await MainActor.run { restartWhenStopped(depth: 0) }
    try await function()
  }
}

/// depth は、外側のループの中で重なっているループの数
@MainActor
private func restartWhenStopped(depth: Int) {
  var depth = depth
  let activities = CFRunLoopActivity([.entry, .exit]).rawValue
  let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { observer, activity in
    if activity == .entry { return depth += 1 }
    if depth > 0 { return depth -= 1 }
    // 呼び出し中の observer は、内側のループで呼ばれない
    CFRunLoopObserverInvalidate(observer)
    MainActor.assumeIsolated { restartWhenStopped(depth: -1) }
    CFRunLoopRun()
  }
  CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
}
