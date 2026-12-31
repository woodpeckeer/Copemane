import AppKit
import CopemaneCore
import KeyboardShortcuts
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsActions {
  let importFromMaccy: () -> Void
  let backups: () -> [URL]
  let restore: (URL) -> Void
  let showFiles: () -> Void
  var backupFailed: () -> Bool = { false }
  var openSponsorPage: () -> Void = {}
}

/// 直近の自動バックアップの結果。設定の画面を開いている間も、変化を表示に反映する。
@MainActor @Observable
final class BackupStatus {
  var failed = false
}

@MainActor
final class SettingsWindowController: NSWindowController {
  private let settings: AppSettings
  private let actions: SettingsActions

  init(settings: AppSettings, actions: SettingsActions) {
    self.settings = settings
    self.actions = actions
    let window = EscapableWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = L10n.text("settings.title")
    window.isReleasedWhenClosed = false
    super.init(window: window)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  func show() {
    open {
      NSApp.activate()
      $0.makeKeyAndOrderFront(nil)
    }
  }

  func closeDiscardingInput() { (window as? EscapableWindow)?.closeDiscardingInput() }

  /// 控えの一覧とログイン時の起動の設定は、画面の外でも変わるため、開くたびに画面を作り直す。
  func open(display: (NSWindow) -> Void) {
    guard let window = window as? EscapableWindow else { return }
    if window.isVisible { return display(window) }
    window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, actions: actions))
    window.center()
    window.layoutIfNeeded()
    display(window)
    // macOS は、表示のときに数の入力欄へフォーカスを移すため、表示の後に置き直す。
    window.keyNavigation.focusFirst()
  }
}

final class EscapableWindow: NSWindow {
  private(set) lazy var keyNavigation = SettingsKeyNavigation(window: self)
  /// 欄が、入力中の値を元に戻す合図。
  static let willDiscardInput = Notification.Name("EscapableWindow.willDiscardInput")
  /// 閉じる途中か。閉じる途中は、キー入力の対象から外れても、入力中の値を元に戻さない。
  private var isClosing = false

  override func cancelOperation(_ sender: Any?) { performClose(sender) }

  @discardableResult
  override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    let isAccepted = super.makeFirstResponder(responder)
    keyNavigation.rememberFocus()
    return isAccepted
  }

  override func resignKey() {
    if !isClosing {
      NotificationCenter.default.post(name: Self.willDiscardInput, object: self)
      // 変換中の文字は欄の値に反映されていないため、値を戻しても消えない。
      if (firstResponder as? NSTextView)?.hasMarkedText() == true { abortEditing() }
    }
    super.resignKey()
  }

  func closeDiscardingInput() {
    NotificationCenter.default.post(name: Self.willDiscardInput, object: self)
    abortEditing()
    close()
  }

  private func abortEditing() {
    ((firstResponder as? NSTextView)?.delegate as? NSTextField)?.abortEditing()
  }

  /// 入力中の値を確定してから閉じる。
  override func close() {
    isClosing = true
    defer { isClosing = false }
    makeFirstResponder(nil)
    super.close()
  }
}

/// 上限の入力欄。入力を終えたときに反映する。
///
/// 上限を減らすと履歴が消えるため、入力の途中でほかのウインドウへ移るか、アプリの側から画面を閉じたときは、元の値に戻す。
private struct LimitField: View {
  let title: String
  @Binding var value: Int
  @State private var typed: Int?
  @FocusState private var isFocused: Bool

  var body: some View {
    TextField(title, value: $typed, format: .number)
      .textFieldStyle(.roundedBorder)
      .focused($isFocused)
      .onAppear { typed = value }
      .onSubmit(apply)
      .onChange(of: isFocused) { if !isFocused { apply() } }
      .onReceive(NotificationCenter.default.publisher(for: EscapableWindow.willDiscardInput)) { _ in typed = value }
      .onExitCommand {
        typed = value
        isFocused = false
      }
  }

  private func apply() {
    if let typed, typed != value { value = typed }
    typed = value
  }
}

struct SettingsView: View {
  @Bindable var settings: AppSettings
  let actions: SettingsActions
  @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
  @State private var loginFailed = false
  @State private var backups: [URL]

  init(settings: AppSettings, actions: SettingsActions) {
    self.settings = settings
    self.actions = actions
    _backups = State(initialValue: actions.backups())
  }

  var body: some View {
    Form {
      if actions.backupFailed() {
        Section { Label(L10n.text("settings.backup.failed"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
      }
      Section(L10n.text("settings.general")) {
        KeyboardShortcuts.Recorder(L10n.text("settings.shortcut"), name: .toggle)
        Toggle(L10n.text("settings.login"), isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
        if loginFailed { Text(L10n.text("settings.login.failed")).foregroundStyle(.red) }
      }
      Section(L10n.text("settings.window")) {
        LabeledContent(L10n.text("settings.theme")) {
          ThemePicker(theme: $settings.style.theme, appearance: settings.style.appearance)
        }
        // 標準の Picker と同じ行の高さ
        LabeledContent(L10n.text("settings.brightness")) {
          ChoiceMenu(label: L10n.text("settings.brightness"), values: WindowStyle.Brightness.allCases,
                     name: { L10n.text("settings.brightness.\($0.rawValue)") }, selection: $settings.style.brightness)
            .frame(height: 18.5)
        }
      }
      Section(L10n.text("settings.history")) {
        LimitField(title: L10n.text("settings.limit"), value: $settings.rules.limit)
        LimitField(title: L10n.text("settings.imageLimit"), value: $settings.imageMegabytes)
        Toggle(L10n.text("settings.universal"), isOn: $settings.rules.recordsUniversalClipboard)
      }
      Section(L10n.text("settings.ignored")) {
        ForEach(settings.rules.ignoredApps.sorted(), id: \.self) { app in
          HStack {
            Text(Self.name(of: app)).help(app)
            Spacer()
            PushButton(title: L10n.text("settings.ignored.remove"),
                       accessibilityName: "\(L10n.text("settings.ignored.remove")) \(Self.name(of: app))") { settings.rules.ignoredApps.remove(app) }
          }
        }
        PushButton(title: L10n.text("settings.ignored.add"), action: addIgnoredApps)
      }
      Section(L10n.text("settings.data")) {
        PushButton(title: L10n.text("settings.import"), action: actions.importFromMaccy)
        backupMenu
        PushButton(title: L10n.text("settings.showFiles"), action: actions.showFiles)
      }
      Section(L10n.text("settings.sponsor")) {
        PushButton(title: L10n.text("sponsor.open"), action: actions.openSponsorPage)
      }
    }
    .formStyle(.grouped)
    .frame(width: 460, height: 640)
  }

  @ViewBuilder private var backupMenu: some View {
    if backups.isEmpty {
      Text(L10n.text("settings.backup.none")).foregroundStyle(.secondary)
    } else {
      ActionMenu(title: L10n.text("settings.restore"),
                 items: backups.map { file in (DataFiles().date(of: file), { restore(file) }) })
    }
  }

  private func restore(_ file: URL) {
    actions.restore(file)
    // 復元の前に残したデータを一覧に加える。
    backups = actions.backups()
  }

  private func setOpensAtLogin(_ isOn: Bool) {
    do {
      if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      loginFailed = false
    } catch {
      loginFailed = true
    }
    opensAtLogin = SMAppService.mainApp.status == .enabled
  }

  private func addIgnoredApps() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.applicationBundle]
    panel.allowsMultipleSelection = true
    panel.directoryURL = URL(filePath: "/Applications")
    guard panel.runModal() == .OK else { return }
    settings.rules.ignoredApps.formUnion(panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
  }

  private static func name(of bundleID: String) -> String {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
    return FileManager.default.displayName(atPath: url.path)
  }
}
