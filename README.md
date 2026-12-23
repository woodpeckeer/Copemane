# Hikidashi

名前と中身を登録し、グループに分けて呼び出せる、自分用のクリップボードアプリ。コピーした文字の履歴も残す。通信はしない。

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

`⌥V` で窓を開き、文字を打って絞り込み、`↑` `↓` で選んで `Return` を押すとクリップボードに載る。貼るときは、元のアプリで `⌘V` を押す。

| キー | 動き |
|---|---|
| `⌘1`〜`⌘9` | 見えている行の上から 1〜9 番目を載せる |
| `⌘C` | 載せて、窓は開いたままにする |
| `←` `→` | 左の一覧を移る（検索中は `⌘[` `⌘]`） |
| `⌘E` | 名前と中身を直す |
| `⌘G` | グループを選ぶ。履歴の項目は、グループを選ぶと登録される |
| `⌘N` / `⇧⌘N` | 項目を作る / グループを作る |
| `⇧↑` `⇧↓` / `⌘A` | 続けて選ぶ / 表示中の項目をすべて選ぶ |
| `⌥↑` `⌥↓` / `⌥⏎` | 選択を変えずに移る / 移った先の項目を選択に足す・外す |
| `⌘⌫` / `⌘Z` | 削除する / 直前の削除や移動を戻す |
| `⌥⌘↑` `⌥⌘↓` | 手動の順番を変える |
| `⇧⌘S` | 並べ替えを切り替える |
| `⌥⌘⌫` | 直近の履歴を 1 件消す |
| `⌘K` | 使える操作の一覧を出す |
| `⌘,` | 設定を開く |
| `⌘Q` | Hikidashi を終了する（コピーの記録も止まる） |

## データの場所

| 場所 | 中身 |
|---|---|
| `~/Library/Application Support/Hikidashi/hikidashi.sqlite` | 登録した項目と履歴。暗号化はしていない |
| `~/Library/Application Support/Hikidashi/Backups/` | 登録した項目、グループ、並べ替えの設定の控え。1 日 1 つ、7 つまで |

控えからは、設定画面の「控えから戻す」で戻せる。戻す前のデータも、同じ一覧から戻せる。登録した項目を削除しても、削除する前の控えには残る。すぐに消したいときは `Backups` の中のファイルも削除する。

保存データを開けずに控えから戻したときは、元のファイルを `hikidashi.sqlite.broken-<時刻>` という名前で同じフォルダに残す。履歴も含むため、不要になったら削除する。

パスワード管理アプリが「残さない」印を付けた中身は記録しない。印を付けないアプリは、設定の「記録しないアプリ」に追加する。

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
