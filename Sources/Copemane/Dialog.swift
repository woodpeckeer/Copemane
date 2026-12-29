import AppKit
import CopemaneCore

/// 知らせと確認の画面。
@MainActor
enum Dialog {
  enum BrokenDataChoice { case restore, startEmpty, showFiles, quit }

  static func show(_ title: String, detail: String = "") {
    _ = run(title, detail: detail, buttons: [L10n.text("common.ok")])
  }

  /// true なら、表示中もアプリを終了できる。
  static func confirm(_ title: String, detail: String = "", action: String, cancel: String = L10n.text("common.cancel"), allowsQuitWhileShown: Bool = false) -> Bool {
    run(title, detail: detail, buttons: [action, cancel], allowsQuitWhileShown: allowsQuitWhileShown) == 0
  }

  static func askAboutBrokenData(reason: String, isMissing: Bool, canRestore: Bool) -> BrokenDataChoice {
    let choices: [(String, BrokenDataChoice)] =
      (canRestore ? [(L10n.text("broken.restore"), .restore)] : [])
      + (isMissing ? [(L10n.text("broken.startEmpty"), .startEmpty)] : [])
      + [(L10n.text("broken.show"), .showFiles), (L10n.text("menu.quit"), .quit)]
    let index = run(L10n.text("broken.title"), detail: L10n.text(isMissing ? "broken.missing" : "broken.detail", reason), buttons: choices.map(\.0))
    return choices[index].1
  }

  /// 押したボタンの番号を返す。
  private static func run(_ title: String, detail: String, buttons: [String], allowsQuitWhileShown: Bool = false) -> Int {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    for button in buttons { alert.addButton(withTitle: button) }
    if buttons.count > 1 { alert.buttons.last?.keyEquivalent = "\u{1b}" }
    if allowsQuitWhileShown { alert.window.preventsApplicationTerminationWhenModal = false }
    NSApp.activate()
    return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  }
}

/// 控えから戻す前の確認の文。
enum RestoreMessage {
  static func detail(keepsCurrentData: Bool) -> String {
    L10n.text("restore.detail") + (keepsCurrentData ? L10n.text("restore.detail.kept") : "")
  }
}

/// 取り込みの失敗時の案内
struct ImportFailure: Equatable {
  /// 開く画面と再試行の有無
  let pane: PrivacyPane?
  let title: String
  let detail: String
}

/// 取り込みの結果の文。
enum ImportMessage {
  static func text(for report: ImportReport) -> String {
    var lines = [L10n.text("import.done", report.imported)]
    if report.alreadyExists > 0 { lines.append(L10n.text("import.exists", report.alreadyExists)) }
    if !report.unsupported.isEmpty {
      let names = report.unsupported.map { $0.isEmpty ? L10n.text("import.untitled") : String($0.prefix(40)) }
      lines.append(L10n.text("import.unsupported", names.joined(separator: ", ")))
    }
    lines.append(L10n.text("import.permissionOff"))
    return lines.joined(separator: "\n")
  }

  static func failure(for error: any Error) -> ImportFailure {
    switch error {
    case MaccyImportError.accessDenied:
      ImportFailure(pane: .filesAndFolders, title: L10n.text("import.denied"), detail: L10n.text("import.denied.detail"))
    case MaccyImportError.notFound:
      ImportFailure(pane: nil, title: L10n.text("import.notFound"), detail: "")
    default:
      ImportFailure(pane: nil, title: L10n.text("import.unreadable"), detail: "")
    }
  }
}
