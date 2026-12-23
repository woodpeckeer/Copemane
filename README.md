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
| `⌘⌫` / `⌘Z` | 削除する / 項目の削除と移動を戻す（グループの削除は戻せない） |
| `⌥⌘↑` `⌥⌘↓` | 手動の順番を変える |
| `⇧⌘S` | 並べ替えを切り替える |
| `⌥⌘⌫` | 直近の履歴を 1 件消す |
| `⌘K` | 使える操作の一覧を出す |
| `⌘,` | 設定を開く |

## データの場所

| 場所 | 中身 |
|---|---|
| `~/Library/Application Support/Hikidashi/hikidashi.sqlite` | 登録した項目と履歴。暗号化はしていない |
| `~/Library/Application Support/Hikidashi/Backups/` | 登録した項目、グループ、並べ替えの設定の控え。1 日 1 つ、7 つまで |

控えからは、設定画面の「控えから戻す」で戻せる。

パスワード管理アプリが「残さない」印を付けた中身は記録しない。印を付けないアプリは、設定の「記録しないアプリ」に追加する。

## 開発

```bash
swift test
```

普段のデータを使わずに試すときは、保存場所を変えて起動する。

```bash
open -n build/Hikidashi.app --args -dataFolder /tmp/hikidashi-test
```

アイコンを描き直すときは `scripts/make-icon.swift` を使う。
