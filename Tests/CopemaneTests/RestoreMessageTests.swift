import Testing
@testable import Copemane

@MainActor
@Suite struct RestoreMessageTests {
  /// ja と en のうち、テストの実行時に L10n.text が返す言語の文
  private func expected(ja: String, en: String) -> String {
    L10n.text("settings.backup.none") == "バックアップはまだありません" ? ja : en
  }

  @Test func theConfirmationSaysTheCurrentDataStaysWhenItIsKept() {
    #expect(
      RestoreMessage.detail(keepsCurrentData: true)
        == expected(
          ja: "登録した項目とグループが、バックアップの内容に置き換わります。バックアップ後の変更は失われます。履歴は残ります。現在のデータは「前回の復元前のデータ」として残ります。",
          en: "Saved items and groups will be replaced with the backup. Later changes will be lost. History is kept. Your current data stays available as “Data before the last restore”"
        )
    )
  }

  @Test func theConfirmationDoesNotPromiseToKeepDataThatIsNotKept() {
    #expect(
      RestoreMessage.detail(keepsCurrentData: false)
        == expected(
          ja: "登録した項目とグループが、バックアップの内容に置き換わります。バックアップ後の変更は失われます。履歴は残ります。",
          en: "Saved items and groups will be replaced with the backup. Later changes will be lost. History is kept"
        )
    )
  }
}
