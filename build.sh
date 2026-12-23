#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="${1:-EchoLog.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp -R BrowserExtension "$APP/Contents/Resources/"
swiftc -module-cache-path "$PWD/.build-cache" -swift-version 5 -parse-as-library -O -target arm64-apple-macos14.0 KalamRecap.swift -o "$APP/Contents/MacOS/KalamRecap" -framework SwiftUI -framework AVFoundation -framework Network -framework AppKit -framework UniformTypeIdentifiers
xattr -cr "$APP"

codesign --force --deep --sign - "$APP"
echo "Built $APP"
