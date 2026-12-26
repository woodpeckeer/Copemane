import CopemaneCore
import Foundation
import Testing
@testable import Copemane

@MainActor
@Suite struct ImportMessageTests {
  @Test func deniedAccessOpensFilesAndFoldersWithTheGuide() {
    #expect(
      ImportMessage.failure(for: MaccyImportError.accessDenied)
        == ImportFailure(pane: .filesAndFolders, title: L10n.text("import.denied"), detail: L10n.text("import.denied.detail"))
    )
  }

  @Test(arguments: [
    (MaccyImportError.notFound as any Error, "import.notFound"),
    (MaccyImportError.unreadable as any Error, "import.unreadable"),
    (CocoaError(.fileReadCorruptFile) as any Error, "import.unreadable"),
  ])
  func otherFailuresShowOnlyTheirMessage(error: any Error, key: String) {
    #expect(ImportMessage.failure(for: error) == ImportFailure(pane: nil, title: L10n.text(key), detail: ""))
  }

  @Test func successEndsWithTheNoteToTurnAccessOff() {
    #expect(
      ImportMessage.text(for: ImportReport(imported: 3))
        == [L10n.text("import.done", 3), L10n.text("import.permissionOff")].joined(separator: "\n")
    )
  }

  @Test func noteToTurnAccessOffFollowsExistingAndSkippedItems() {
    let report = ImportReport(imported: 3, alreadyExists: 2, unsupported: ["画像", ""])
    let lines = [
      L10n.text("import.done", 3),
      L10n.text("import.exists", 2),
      L10n.text("import.unsupported", "画像, " + L10n.text("import.untitled")),
      L10n.text("import.permissionOff"),
    ]
    #expect(ImportMessage.text(for: report) == lines.joined(separator: "\n"))
  }
}
