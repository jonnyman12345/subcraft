#!/bin/zsh
# 构建 SubCraft（macOS，macOS 14+，Apple 芯片；需要 Xcode Command Line Tools）
set -eu
cd "${0:A:h}"

APP=SubCraft.app
swift build -c release --product SubCraft

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -f .build/release/SubCraft "$APP/Contents/MacOS/SubCraft"
cp -f Resources/Info.plist "$APP/Contents/Info.plist"
cp -f Resources/SubCraft.icns "$APP/Contents/Resources/SubCraft.icns"
cp -f Resources/Lake.mp4 "$APP/Contents/Resources/Lake.mp4"
cp -f vendor/WhisperKit/LICENSE "$APP/Contents/Resources/WhisperKit-LICENSE.txt"
codesign --force --deep --sign - "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Built: $PWD/$APP"
