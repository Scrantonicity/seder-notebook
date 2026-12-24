#!/bin/bash
# Generates SederNotebook.xcodeproj with XcodeGen as its makers publish it, checked against its
# sum. Homebrew has none ready for a Mac with an Intel processor, and builds it for ten minutes.
set -euo pipefail
VERSION=2.49.1
SUM=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
DIR=$(mktemp -d)
curl -fsSL --retry 5 --retry-all-errors -o "$DIR/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SUM  $DIR/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$DIR/xcodegen.zip" -d "$DIR"
"$DIR/xcodegen/bin/xcodegen" generate
