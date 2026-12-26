import Testing
@testable import Copemane

@Suite struct PrivacyPaneTests {
  @Test(arguments: [
    (PrivacyPane.filesAndFolders, "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppContainer"),
    (PrivacyPane.pasteboard, "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Pasteboard"),
  ])
  func opensItsSystemSettingsScreen(pane: PrivacyPane, url: String) {
    #expect(pane.url?.absoluteString == url)
  }
}
