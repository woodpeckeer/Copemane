# Copemane

[English](README.md)

Copemane（コペマネ）は「コピペマネージャー」の略。名前と値を登録し、グループに分けて呼び出せる、macOS 用のクリップボードアプリ。コピーした文字と画像の履歴も残す。通信はしない。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-ja-dark.png">
  <img alt="Copemane のウインドウ。左にグループ、右に名前と値の一覧が並ぶ" src="docs/images/window-ja-light.png" width="720">
</picture>

macOS 27 以降で動く。

## 導入と更新

ビルド済みのアプリは配布していない。ビルドには Xcode 27 以降が必要で、Command Line Tools だけではビルドできない。`xcode-select -p` の結果が Xcode の中のパスでなければ、先に `sudo xcode-select -s /Applications/Xcode.app` を実行する。

動いている Copemane があれば、終了してから実行する。

```bash
SIGN_IDENTITY=- scripts/build-app.sh && ditto build/Copemane.app /Applications/Copemane.app
```

`SIGN_IDENTITY=-` は、証明書を使わない署名。更新のたびに、クリップボードの読み取りの許可を求められることがある。「Apple Development」の証明書があれば、`SIGN_IDENTITY=-` を付けずに実行する。

## 使い方

`⌥V` でウインドウを開き、文字を入力して絞り込み、`↑` `↓` で選択して `Return` を押すとクリップボードにコピーされる。元のアプリで `⌘V` を押してペーストする。

<img alt="ウインドウを開き、文字を打って絞り込み、項目をコピーし、グループを切り替える様子" src="docs/images/demo-ja.gif" width="720">

| キー | 動き |
|---|---|
| `⌘1`〜`⌘9` | 見えている行の上から 1〜9 番目をコピーして閉じる |
| `⌘C` | ウインドウを閉じずにコピーする |
| `←` `→` | 左の一覧の選択を移動する（検索中は `⌘[` `⌘]`） |
| `⌘E` | 名前と値を編集する |
| `⌘G` | グループに移動する。履歴の項目は、グループを選択すると登録される |
| `⌘N` / `⇧⌘N` | 項目を追加する / グループを追加する |
| `⇧↑` `⇧↓` / `⌘A` | 連続して選択する / 表示中の項目をすべて選択する |
| `⌥↑` `⌥↓` / `⌥⏎` | 選択を変えずに移動する / 移動先の項目を選択・選択解除する |
| `⌘⌫` / `⌘Z` | 削除する / 直前の削除や移動を取り消す |
| `⌥⌘↑` `⌥⌘↓` | 上下に移動する（並び順が「手動」のとき） |
| `⇧⌘S` | 並び順を切り替える |
| `⌥⌘⌫` | 最新の履歴を 1 件削除する |
| `⌘K` | 使用できる操作の一覧を表示する |
| `⌘,` | 設定を開く |
| `⌘Q` | Copemane を終了する（コピーの記録も止まる） |

## 見た目

設定で、窓の配色（シンプル、ブラウン）を縮図で見比べて選べる。明るさ（Mac に合わせる、ライト、ダーク）も選べる。配色の初期値は「シンプル」で、README の画像は「ブラウン」。

## 画像

- 文字と画像の両方を持つコピーは、文字として残す。Finder でコピーしたファイルは、画像として残さない
- 1 枚 10 MB まで残す。履歴の画像の合計が 500 MB を超えると、古い画像から削除する。合計は設定で変更できる
- 登録した画像は合計に数えず、自動では削除しない。編集できるのは名前だけ
- 画像を削除しても、保存データのファイルは小さくならない。空いた分は次の画像に使う
- 画像を含む複数の項目は、まとめてコピーできない

## データの場所

| 場所 | 内容 |
|---|---|
| `~/Library/Application Support/Copemane/copemane.sqlite` | 登録した項目と履歴。暗号化はしていない |
| `~/Library/Application Support/Copemane/Backups/` | 登録した項目、グループ、並び順の設定のバックアップ。1 日 1 つ、7 つまで。登録した画像は `images` フォルダに 1 つずつ |

設定画面の「バックアップから復元」で復元できる。復元前のデータも、同じ一覧から復元できる。登録した項目を削除しても、削除する前のバックアップには残る。すぐに削除したいときは `Backups` の中のファイルも削除する。

保存データを開けずにバックアップから復元したときは、元のファイルを `copemane.sqlite.broken-<時刻>` という名前で同じフォルダに残す。履歴も含むため、不要になったら削除する。

パスワード管理アプリが「残さない」印を付けた内容は記録しない。印を付けないアプリは、設定の「記録しないアプリ」に追加する。

## 開発

```bash
swift test
```

普段のデータを使わずに試すときは、保存場所を変えて起動する。

```bash
open -n build/Copemane.app --args -dataFolder "$(mktemp -d)"
```

試している間にコピーした文字と画像も、試験用の場所に記録する。

アプリのアイコンは `Resources/AppIcon.icon` で、Xcode に付属する Icon Composer で開いて直せる。`scripts/build-app.sh` がアプリに組み込む。メニューバーのアイコンは `Sources/Copemane/Resources/MenuBarIcon.svg`。

## ライセンス

[MIT](LICENSE)。使用しているライブラリのライセンスは [THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt)。
