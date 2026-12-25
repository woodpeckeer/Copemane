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

  /// 控えの一覧とログイン時の起動の設定は、画面の外でも変わるため、開くたびに画面を作り直す。
  func show() {
    guard let window else { return }
    if !window.isVisible {
      window.contentViewController = NSHostingController(rootView: SettingsView(settings: settings, actions: actions))
      window.center()
    }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }
}

final class EscapableWindow: NSWindow {
  override func cancelOperation(_ sender: Any?) { performClose(sender) }

  /// 入力中の値を確定してから閉じる。
  override func close() {
    makeFirstResponder(nil)
    super.close()
  }
}

/// 上限の入力欄。入力を終えたときに反映する。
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

  var body: some View {
    Form {
      Section(L10n.text("settings.general")) {
        KeyboardShortcuts.Recorder(L10n.text("settings.shortcut"), name: .toggle)
        Toggle(L10n.text("settings.login"), isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
        if loginFailed { Text(L10n.text("settings.login.failed")).foregroundStyle(.red) }
      }
      Section(L10n.text("settings.window")) {
        Picker(L10n.text("settings.theme"), selection: $settings.style.theme) {
          ForEach(WindowStyle.Theme.allCases, id: \.self) { Text(L10n.text("settings.theme.\($0.rawValue)")) }
        }
        Picker(L10n.text("settings.brightness"), selection: $settings.style.brightness) {
          ForEach(WindowStyle.Brightness.allCases, id: \.self) { Text(L10n.text("settings.brightness.\($0.rawValue)")) }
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
            Button(L10n.text("settings.ignored.remove")) { settings.rules.ignoredApps.remove(app) }
          }
        }
        Button(L10n.text("settings.ignored.add"), action: addIgnoredApps)
      }
      Section(L10n.text("settings.data")) {
        Button(L10n.text("settings.import"), action: actions.importFromMaccy)
        backupMenu
        Button(L10n.text("settings.showFiles"), action: actions.showFiles)
      }
    }
    .formStyle(.grouped)
    .frame(width: 460, height: 640)
  }

  @ViewBuilder private var backupMenu: some View {
    let backups = actions.backups()
    if backups.isEmpty {
      Text(L10n.text("settings.backup.none")).foregroundStyle(.secondary)
    } else {
      Menu(L10n.text("settings.restore")) {
        ForEach(backups, id: \.self) { file in
          Button(DataFiles().date(of: file)) { actions.restore(file) }
        }
      }
      .menuStyle(.button)
      .fixedSize()
    }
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
