#!/bin/bash
# build/Hikidashi.app を組み立てて署名する。
set -euo pipefail
cd "$(dirname "$0")/.."

# テスト用のビルドと同時に動かせるよう、作業場所を分ける。
options=(-c release --scratch-path .build-app)
swift build "${options[@]}"
bin=$(swift build "${options[@]}" --show-bin-path)

app=build/Hikidashi.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/Hikidashi" "$app/Contents/MacOS/"
cp -R "$bin"/*.bundle "$app/Contents/Resources/"

codesign --force --options runtime --sign "Apple Development" "$app"
codesign --verify --deep --strict "$app"
echo "$app"
