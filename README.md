# Hikidashi

名前と値を登録し、グループに分けて呼び出せる、自分用のクリップボードアプリ。コピーした文字の履歴も残す。通信はしない。

macOS 27 以降で動く。

## 導入と更新

Xcode と「Apple Development」の証明書が要る。

```bash
scripts/build-app.sh
```

`build/Hikidashi.app` ができる。動いている Hikidashi を終了してから、`/Applications` の Hikidashi を置き換える。

```bash
ditto build/Hikidashi.app /Applications/Hikidashi.app
```

## 使い方

`⌥V` でウインドウを開き、文字を入力して絞り込み、`↑` `↓` で選択して `Return` を押すとクリップボードにコピーされる。元のアプリで `⌘V` を押してペーストする。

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
| `⌘Q` | Hikidashi を終了する（コピーの記録も止まる） |

## データの場所

| 場所 | 内容 |
|---|---|
| `~/Library/Application Support/Hikidashi/hikidashi.sqlite` | 登録した項目と履歴。暗号化はしていない |
| `~/Library/Application Support/Hikidashi/Backups/` | 登録した項目、グループ、並び順の設定のバックアップ。1 日 1 つ、7 つまで |

設定画面の「バックアップから復元」で復元できる。復元前のデータも、同じ一覧から復元できる。登録した項目を削除しても、削除する前のバックアップには残る。すぐに削除したいときは `Backups` の中のファイルも削除する。

保存データを開けずにバックアップから復元したときは、元のファイルを `hikidashi.sqlite.broken-<時刻>` という名前で同じフォルダに残す。履歴も含むため、不要になったら削除する。

パスワード管理アプリが「残さない」印を付けた内容は記録しない。印を付けないアプリは、設定の「記録しないアプリ」に追加する。

## 開発

```bash
swift test
```

普段のデータを使わずに試すときは、保存場所を変えて起動する。

```bash
open -n build/Hikidashi.app --args -dataFolder "$(mktemp -d)"
```

試している間にコピーした文字も、試験用の場所に記録する。

アイコンの絵は `scripts/make-icon.swift` で描く。直したら、次の 2 行で `Resources/AppIcon.icns` に書き出す。

```bash
swift scripts/make-icon.swift /tmp/AppIcon.iconset
iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
```
