import AppKit
import CopemaneCore

/// 知らせと確認の画面。
@MainActor
enum Dialog {
  enum BrokenDataChoice { case restore, startEmpty, showFiles, quit }

  static func show(_ title: String, detail: String = "") {
    _ = run(title, detail: detail, buttons: [L10n.text("common.ok")])
  }

  static func confirm(_ title: String, detail: String = "", action: String, cancel: String = L10n.text("common.cancel")) -> Bool {
    run(title, detail: detail, buttons: [action, cancel]) == 0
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
  private static func run(_ title: String, detail: String, buttons: [String]) -> Int {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = detail
    for button in buttons { alert.addButton(withTitle: button) }
    if buttons.count > 1 { alert.buttons.last?.keyEquivalent = "\u{1b}" }
    NSApp.activate()
    return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  }
}

/// 取り込みに失敗したときの応じ方。
struct ImportFailure: Equatable {
  /// 開く設定画面。開かないときは nil。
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
    return lines.joined(separator: "\n")
  }

  static func text(for error: any Error) -> String {
    switch error {
    case MaccyImportError.notFound: L10n.text("import.notFound")
    case MaccyImportError.accessDenied: L10n.text("import.denied")
    default: L10n.text("import.unreadable")
    }
  }

  static func failure(for error: any Error) -> ImportFailure {
    ImportFailure(pane: nil, title: "", detail: "")
  }
}
