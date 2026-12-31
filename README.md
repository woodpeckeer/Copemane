# Copemane

[日本語](README.ja.md)

Copemane (ko-peh-mah-neh) is short for *copy-paste manager* in Japanese. It is a clipboard app for macOS that keeps the text you reuse as name and value pairs, sorted into groups. It also keeps a history of the text and images you copy. It never connects to the network.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-en-dark.png">
  <img alt="The Copemane window: groups on the left, saved names and values on the right" src="docs/images/window-en-light.png" width="720">
</picture>

- **Named items:** save an address, a command, or a reply under a name, and find it by typing the name
- **Groups:** sort items into groups, move several at once, and undo with `⌘Z`
- **Keyboard first:** open, search, copy, edit, and organize without the mouse
- **History:** recent text and images, with apps you can exclude
- **Backups:** saved items are backed up once a day on your Mac
- **Import from Maccy**
- English and Japanese

Requires macOS 27 or later. The prebuilt app needs a Mac with Apple silicon.

## Install

1. Download `Copemane.zip` from the [latest release](https://github.com/woodpeckeer/Copemane/releases/latest) and open it to unzip
2. If Copemane is running, quit it. Move `Copemane.app` to the Applications folder
3. Open Copemane. macOS says that it could not verify the app. Click "Done"
4. Open System Settings > Privacy & Security, scroll down, and click "Open Anyway" next to the message about Copemane

The app is not notarized by Apple, so macOS blocks it the first time. You may need to repeat steps 3 and 4 after each update, and macOS may ask again for permission to read the clipboard. If you prefer not to override the warning, build the app yourself.

### Build from source

You need Xcode 27 or later to build it; the Command Line Tools alone are not enough. If `xcode-select -p` does not print a path inside Xcode, run `sudo xcode-select -s /Applications/Xcode.app` first.

If Copemane is running, quit it before you run this:

```bash
SIGN_IDENTITY=- scripts/build-app.sh && ditto build/Copemane.app /Applications/Copemane.app
```

`SIGN_IDENTITY=-` signs the app without a certificate, like the prebuilt app. macOS may ask again for permission to read the clipboard after each update. If you have an "Apple Development" certificate, leave out `SIGN_IDENTITY=-`.

## Usage

Press `⌥V` to open the window, type to filter, choose with `↑` `↓`, and press `Return` to copy. Then paste with `⌘V` in your app.

<img alt="Opening the window, filtering by typing, copying an item, and switching groups" src="docs/images/demo-en.gif" width="720">

| Key | Action |
|---|---|
| `⌘1`–`⌘9` | Copy the first to ninth visible row and close |
| `⌘C` | Copy and keep the window open |
| `←` `→` | Move between groups (`⌘[` `⌘]` while searching) |
| `⌘E` | Edit the name and value |
| `⌘G` | Move to a group. A history item is saved when you choose a group |
| `⌘N` / `⇧⌘N` | New item / new group |
| `⇧↑` `⇧↓` / `⌘A` | Extend the selection / select all |
| `⌥↑` `⌥↓` / `⌥⏎` | Move without changing the selection / select or deselect the current item |
| `⌘⌫` / `⌘Z` | Delete / undo the last deletion or move |
| `⌥⌘↑` `⌥⌘↓` | Reorder (when sorted manually) |
| `⇧⌘S` | Change the sort order |
| `⌥⌘⌫` | Remove the latest history item |
| `⌘K` | Show every available action |
| `⌘,` | Settings |
| `⌘Q` | Quit (recording stops) |

## Look

In Settings, compare small previews to choose the window colors (Simple or Brown), and set the appearance (Match System, Light or Dark). The default is Simple; the pictures on this page show Brown.

## Images

- A copy that has both text and an image is kept as text. Files copied in Finder are not kept as images
- Images up to 10 MB are kept. When history images exceed 500 MB in total, the oldest are removed. You can change the total in Settings
- Saved images do not count toward the total and are never removed automatically

## Import from Maccy

Choose "Import from Maccy" in Settings to add your Maccy pins as saved items.

Copemane needs Full Disk Access to read Maccy data. Without it, Copemane opens Files & Folders in System Settings and explains what to turn on. This is separate from the permission to read the clipboard that you use every day.

- With Full Disk Access, Copemane can read almost all files, including other apps' data. Copemane uses it only to read Maccy data, imports only the pins, and never connects to the network
- You can turn Full Disk Access off after importing. The other features keep working
- After you update the prebuilt app or an app signed with `SIGN_IDENTITY=-`, Full Disk Access may stay on but stop working. Turn it off and on again. If that does not help, remove Copemane with − in the list and add it again with +

## Privacy and data

- Data stays in `~/Library/Application Support/Copemane/`. **It is not encrypted**
- Content that password managers mark as concealed is not recorded. Add apps that do not mark it to "Apps not recorded" in Settings
- `Backups/` keeps up to seven backups of your saved items, made at most once a day. An item you delete stays in older backups until they are replaced
- If the automatic backup fails, the menu bar icon shows "!". Settings explains what to check
- If the data cannot be opened and a backup is restored, the original file stays in the same folder as `copemane.sqlite.broken-<time>`. It contains your history, so delete it when you no longer need it

## Support

Donations are welcome through [GitHub Sponsors](https://github.com/sponsors/woodpeckeer). All features work whether or not you donate.

After you copy 30 items and close the list, Copemane shows a small window asking for a donation. If you close it, it can appear again after 90 days. It never appears again if you check "Don’t show this again" before closing it, or open the donation page.

## Development

```bash
swift test
```

To try a build without touching your data, use another data folder:

```bash
open -n build/Copemane.app --args -dataFolder "$(mktemp -d)"
```

To release a version, set `CFBundleShortVersionString` in `Resources/Info.plist`, then push a tag with the same version, such as `v0.1.0`. GitHub Actions builds the app and attaches it to a draft release. Check the draft, then publish it.

## License

[MIT](LICENSE). Licenses of the libraries used are in [THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt).
