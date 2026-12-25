#!/bin/bash
# build/Copemane.app を組み立てて署名する。
set -euo pipefail
cd "$(dirname "$0")/.."

# swift test と同時にビルドできるよう、出力先を分ける。
options=(-c release --scratch-path .build-app)
swift build "${options[@]}"
bin=$(swift build "${options[@]}" --show-bin-path)

app=build/Copemane.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE THIRD_PARTY_LICENSES.txt "$app/Contents/Resources/"
# actool は相対パスを今のフォルダ以外から探すことがあるため、絶対パスで渡す。
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 27.0 --output-partial-info-plist "$PWD/.build-app/icon.plist" \
  --errors --warnings --output-format human-readable-text
cp "$bin/Copemane" "$app/Contents/MacOS/"
cp -R "$bin"/*.bundle "$app/Contents/Resources/"

codesign --force --options runtime --sign "${SIGN_IDENTITY:-Apple Development}" "$app"
codesign --verify --deep --strict "$app"
echo "$app"
