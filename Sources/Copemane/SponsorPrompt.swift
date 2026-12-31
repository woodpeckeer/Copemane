import Foundation

/// 寄付のお願いの表示
///
/// 項目をコピーして一覧のウインドウを閉じた後に表示する。
@MainActor
final class SponsorPrompt {
  private let reminder: SponsorReminder
  private let delay: TimeInterval
  private let isMainPanelOpen: () -> Bool
  /// ブラウザで寄付ページを開く処理。開けなければ false を返す。
  private let openBrowser: () -> Bool
  private let showPanel: (SponsorPanel) -> Void
  private var hasCopied = false
  private(set) var panel: SponsorPanel?

  init(reminder: SponsorReminder, delay: TimeInterval = 1, isMainPanelOpen: @escaping () -> Bool,
       openBrowser: @escaping () -> Bool, showPanel: @escaping (SponsorPanel) -> Void = { $0.show(in: .mouseScreen) }) {
    self.reminder = reminder
    self.delay = delay
    self.isMainPanelOpen = isMainPanelOpen
    self.openBrowser = openBrowser
    self.showPanel = showPanel
  }

  func didCopy() {
    reminder.countCopy()
    hasCopied = true
  }

  func didCloseMainPanel() {
    guard hasCopied else { return }
    hasCopied = false
    guard reminder.canAsk(at: .now) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.askIfPossible(at: .now) }
  }

  func askIfPossible(at now: Date) {
    guard panel == nil, !isMainPanelOpen(), reminder.canAsk(at: now) else { return }
    // 閉じる前にアプリが強制終了しても、続けて表示しない。
    reminder.askAgainLater(after: now)
    let panel = SponsorPanel(openPage: { [weak self] in self?.openPage() }) { [weak self] neverAsks in self?.didClose(neverAsks: neverAsks) }
    self.panel = panel
    showPanel(panel)
  }

  /// 寄付ページを開き、以後はお願いを表示しない。
  func openPage() {
    guard openBrowser() else { return }
    reminder.neverAskAgain()
    panel?.close()
  }

  private func didClose(neverAsks: Bool) {
    if neverAsks { reminder.neverAskAgain() } else { reminder.askAgainLater(after: .now) }
    // ウインドウは閉じる処理の途中のため、終わるまで解放しない。
    let closing = panel
    panel = nil
    DispatchQueue.main.async { _ = closing }
  }
}
