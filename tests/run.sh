#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
node tests/classifier-test.cjs
node tests/metadata-test.cjs
node tests/tracker-test.cjs
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p .build-cache
# Build the model tests from the actual application model, excluding the app UI entry point.
sed '/^let appBackground = /,$d' KalamRecap.swift > "$scratch/ModelUnderTest.swift"
cat tests/ModelTest.swift >> "$scratch/ModelUnderTest.swift"
swiftc -module-cache-path "$PWD/.build-cache" -swift-version 5 -parse-as-library -O -target arm64-apple-macos14.0 "$scratch/ModelUnderTest.swift" -o "$scratch/model-test" -framework SwiftUI -framework AVFoundation -framework Network -framework AppKit -framework UniformTypeIdentifiers
"$scratch/model-test"
