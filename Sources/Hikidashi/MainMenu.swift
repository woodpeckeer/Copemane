import AppKit

/// 画面には出ないが、⌘C、⌘V、⌘Q などを効かせるために要るメニュー。
@MainActor
enum MainMenu {
  static func make(target: AnyObject, openSettings: Selector) -> NSMenu {
    let app = NSMenu(title: L10n.text("app.name"))
    app.addItem(withTitle: L10n.text("menu.settings"), action: openSettings, keyEquivalent: ",").target = target
    app.addItem(withTitle: L10n.text("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    app.addItem(withTitle: L10n.text("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let edit = NSMenu(title: L10n.text("menu.edit"))
    edit.addItem(withTitle: L10n.text("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: L10n.text("menu.redo"), action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: L10n.text("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: L10n.text("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: L10n.text("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: L10n.text("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

    let main = NSMenu()
    for menu in [app, edit] {
      let item = NSMenuItem()
      item.submenu = menu
      main.addItem(item)
    }
    return main
  }
}
