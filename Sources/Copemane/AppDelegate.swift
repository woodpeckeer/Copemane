import AppKit
import CopemaneCore
import KeyboardShortcuts
import os

extension KeyboardShortcuts.Name {
  static let toggle = Self("toggle", initial: .init(.v, modifiers: [.option]))
}

/// 部品を組み立てて、起動から終了までを受け持つ。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private static let backupInterval: TimeInterval = 60 * 60
  private static let log = Logger(subsystem: "io.github.woodpeckeer.Copemane", category: "app")

  private let files = DataFiles()
  private var lock: InstanceLock?
  private var parts: Parts?
  private var statusItem: NSStatusItem?
  private lazy var statusMenu = StatusMenu(target: self, actions: StatusMenu.Actions(
    open: #selector(openPanel), togglePause: #selector(togglePause), openSettings: #selector(openSettings), quit: #selector(quit)))
  private var backupTimer: Timer?
  private var settingsWindow: SettingsWindowController?
  private var isImporting = false
  private let backupStatus = BackupStatus()
  private lazy var sponsorPrompt = SponsorPrompt(
    reminder: SponsorReminder(defaults: .standard), isMainPanelOpen: { [weak self] in self?.parts?.panel.isOpen == true },
    openBrowser: {
      if NSWorkspace.shared.open(SponsorPanel.page) { return true }
      AppDelegate.log.error("寄付のページを開けない")
      return false
    })

  private struct Parts {
    let store: Store
    let settings: AppSettings
    let monitor: ClipboardMonitor
    let model: MainModel
    let panel: PanelController
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    do {
      lock = try InstanceLock(folder: files.folder)
    } catch {
      showUnusableFolder(error)
      return NSApp.terminate(nil)
    }
    guard lock != nil else { return NSApp.terminate(nil) }
    Leftovers.remove(dataFolder: files.folder)

    NSApp.mainMenu = MainMenu.make(target: self, openSettings: #selector(openSettings))
    guard let store = openStore() else { return NSApp.terminate(nil) }
    start(with: store)
  }

  /// 起動中にもう一度開かれたら、窓を出す。
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if settingsWindow?.window?.isVisible != true { parts?.panel.open() }
    return true
  }

  /// チェックボックスの状態を記録するため、寄付のお願いを閉じてから終了する。
  func applicationWillTerminate(_ notification: Notification) { sponsorPrompt.panel?.close() }

  // MARK: - 組み立て

  private func start(with store: Store) {
    let recorder = HistoryRecorder(store: store)
    let settings = AppSettings(defaults: .standard, recorder: recorder)
    let monitor = ClipboardMonitor(
      pasteboard: .general, recorder: recorder, rules: { settings.rules },
      frontmostApp: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    )
    let model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: .general)
    let panel = PanelController(model: model, defaults: .standard, style: settings.style)
    parts = Parts(store: store, settings: settings, monitor: monitor, model: model, panel: panel)

    model.canReadClipboard = { monitor.canRead }
    model.checkClipboard = { monitor.check() }
    model.isRecordingPaused = { settings.rules.isPaused }
    model.historyLimit = { settings.rules.limit }
    model.historyImageBytes = { settings.rules.imageBytes }
    model.onTogglePause = { [weak self] in self?.togglePause() }
    model.onOpenSettings = { [weak self] in self?.openSettings() }
    model.onQuit = { NSApp.terminate(nil) }
    model.onImport = { [weak self] in self?.importFromMaccy() }
    model.onOpenPrivacySettings = { [weak self] in self?.openPrivacySettings(.pasteboard) }
    model.onCopy = { [weak self] in self?.sponsorPrompt.didCopy() }
    panel.onClose = { [weak self] in self?.sponsorPrompt.didCloseMainPanel() }
    monitor.onChange = { if panel.isOpen { model.reload() } }
    settings.onChange = { [weak self] in
      self?.updateStatusItem()
      model.reload()
    }
    settings.onStyleChange = { panel.style = $0 }

    makeStatusItem()
    panel.prepare()
    KeyboardShortcuts.onKeyDown(for: .toggle) { panel.toggle() }
    monitor.start()
    backUp()
    let timer = Timer(timeInterval: Self.backupInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.backUp() }
    }
    timer.tolerance = Self.backupInterval / 10
    RunLoop.main.add(timer, forMode: .common)
    backupTimer = timer
  }

  private func backUp() {
    guard let store = parts?.store else { return }
    backupStatus.failed = !Self.backUp(files.backup, store: store, now: .now)
    updateStatusItem()
  }

  /// 今日の控えを作り、失敗したら false を返す。不要な画像を消せないだけなら true を返す。
  static func backUp(_ backup: Backup, store: Store, now: Date) -> Bool {
    do {
      guard try backup.runIfNeeded(store: store, now: now) != nil else { return true }
    } catch {
      log.error("控えを作れない: \(String(describing: type(of: error)), privacy: .public)")
      return false
    }
    do {
      try backup.removeUnusedImages()
    } catch {
      log.error("控えの不要な画像を消せない: \(String(describing: type(of: error)), privacy: .public)")
    }
    return true
  }

  // MARK: - メニューバー

  private func makeStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.menu = statusMenu.menu
    statusItem = item
    updateStatusItem()
  }

  private func updateStatusItem() {
    let isPaused = parts?.settings.rules.isPaused == true
    statusItem?.button?.show(isPaused: isPaused, backupFailed: backupStatus.failed)
    statusMenu.show(isPaused: isPaused, backupFailed: backupStatus.failed)
  }

  // メニューが閉じ終わってから開き、窓が入力を受け取れるようにする。
  @objc private func openPanel() { DispatchQueue.main.async { self.parts?.panel.open() } }
  @objc private func togglePause() { parts?.settings.rules.isPaused.toggle() }
  @objc private func quit() { NSApp.terminate(nil) }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let parts, !parts.model.finishEditing() else { return .terminateNow }
    return Dialog.confirm(L10n.text("quit.unsaved"), detail: L10n.text("quit.unsaved.detail"), action: L10n.text("quit.discard")) ? .terminateNow : .terminateCancel
  }

  // MARK: - 設定

  @objc private func openSettings() {
    guard let parts else { return }
    parts.panel.close()
    let actions = SettingsActions(
      importFromMaccy: { [weak self] in self?.importFromMaccy() },
      backups: { [files] in ((try? files.backup.list()) ?? []) + [files.backup.beforeRestore].compactMap(\.self) },
      restore: { [weak self] in self?.restore($0) },
      showFiles: { [files] in NSWorkspace.shared.activateFileViewerSelecting([files.database]) },
      backupFailed: { [backupStatus] in backupStatus.failed },
      openSponsorPage: { [weak self] in self?.sponsorPrompt.openPage() }
    )
    let window = settingsWindow ?? SettingsWindowController(settings: parts.settings, actions: actions)
    settingsWindow = window
    window.show()
  }

  private func openPrivacySettings(_ pane: PrivacyPane) {
    parts?.panel.close()
    guard let url = pane.url else {
      return Self.log.error("システム設定の画面の URL を作れない: \(String(describing: pane), privacy: .public)")
    }
    if !NSWorkspace.shared.open(url) {
      Self.log.error("システム設定の画面を開けない: \(String(describing: pane), privacy: .public)")
    }
  }

  // MARK: - 取り込みと控え

  /// 読み込みと保存の間に画面が止まらないよう、裏で読む。
  private func importFromMaccy() {
    guard let parts, !isImporting else { return }
    // Task が走る前の二度押しも弾けるよう、ここで立てる。
    isImporting = true
    parts.panel.close()
    Task {
      defer { isImporting = false }
      // 案内で「再試行」が選ばれる限り、読み込みを繰り返す。
      while true {
        let result = await Task.detached { [store = parts.store] in
          Result { try MaccyImporter().importPins(into: store) }
        }.value
        parts.model.reload()
        switch result {
        case .success(let report):
          return Dialog.show(ImportMessage.text(for: report))
        case .failure(let error):
          let failure = ImportMessage.failure(for: error)
          guard let pane = failure.pane else { return Dialog.show(failure.title, detail: failure.detail) }
          // 自分の設定ウインドウを閉じ、システム設定を見せる。利用者が閉じたのではないため、入力中の上限は確定しない。
          settingsWindow?.closeDiscardingInput()
          openPrivacySettings(pane)
          guard Dialog.confirm(failure.title, detail: failure.detail, action: L10n.text("import.retry"), allowsQuitWhileShown: true) else { return }
        }
      }
    }
  }

  private func restore(_ file: URL) {
    guard let parts, parts.model.finishEditing() else { return }
    let detail = RestoreMessage.detail(keepsCurrentData: (try? files.backup.keepsCurrentData(of: parts.store)) ?? false)
    guard Dialog.confirm(L10n.text("restore.title", files.date(of: file)), detail: detail, action: L10n.text("restore.confirm")) else { return }
    do {
      let missing = try files.backup.restoreKeepingCurrent(file, into: parts.store)
      parts.model.forgetUndo()
      parts.model.reload()
      Dialog.show(L10n.text("restore.done"), detail: missingImagesText(missing))
    } catch {
      Dialog.show(L10n.text("restore.failed"))
    }
  }

  private func missingImagesText(_ count: Int) -> String {
    count == 0 ? "" : L10n.text("restore.missingImages", count)
  }

  // MARK: - 保存データを開けないとき

  private func openStore() -> Store? {
    let path = files.database.path
    // 控えがあるのに保存データが無ければ、空のデータで始めてよいかを聞く。
    let isMissing = Store.isDataMissing(at: path) && (try? files.backup.list())?.isEmpty == false
    var failure = ""
    if !isMissing {
      do {
        return try Store(path: path)
      } catch {
        failure = error.localizedDescription
      }
    }
    while true {
      let backups = (try? files.backup.list()) ?? []
      switch Dialog.askAboutBrokenData(reason: failure, isMissing: isMissing, canRestore: !backups.isEmpty) {
      case .restore:
        do {
          let (store, used, missingImages) = try Store.replacingBrokenFile(at: path, withFirstReadableOf: backups, now: .now)
          let missing = missingImagesText(missingImages)
          let restored = L10n.text("broken.restored", files.date(of: used))
          if isMissing {
            Dialog.show(restored, detail: missing)
          } else if Dialog.confirm(restored, detail: [missing, L10n.text("broken.kept")].filter { !$0.isEmpty }.joined(separator: "\n\n"), action: L10n.text("broken.show"), cancel: L10n.text("common.ok")) {
            NSWorkspace.shared.activateFileViewerSelecting([files.database])
          }
          return store
        } catch {
          failure = error.localizedDescription
        }
      case .startEmpty:
        do {
          return try Store(path: path)
        } catch {
          failure = error.localizedDescription
        }
      case .showFiles: NSWorkspace.shared.open(files.folder)
      case .quit: return nil
      }
    }
  }

  private func showUnusableFolder(_ error: any Error) {
    Dialog.show(L10n.text("broken.title"), detail: error.localizedDescription)
  }
}
