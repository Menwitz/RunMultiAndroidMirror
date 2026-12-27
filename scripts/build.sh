#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
bundle="${1:?Specify the destination app path}"
mkdir -p "$bundle/Contents/MacOS"
cp Mac/Info.plist "$bundle/Contents/"
plutil -lint "$bundle/Contents/Info.plist"
# A local signature gives macOS a stable bundle identifier for the menu app.
xcrun swiftc -swift-version 5 Mac/*.swift -o "$bundle/Contents/MacOS/AndroidMirror"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
