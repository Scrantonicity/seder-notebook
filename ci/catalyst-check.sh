#!/bin/sh
# Local check of the UIKit side without Xcode.
#
# The Command Line Tools SDK carries Mac Catalyst (UIKit, SwiftUI, PencilKit and Swift Testing built
# for ios-macabi). So every file of the app type-checks here as an iPadOS 17 build does, and the whole
# test suite, the `#if canImport(UIKit)` tests too, runs in seconds as one Catalyst executable.
# CI on an iPad simulator stays the gate: Catalyst is not iPadOS (found so far: none that mattered).
#
#   catalyst-check.sh typecheck          every App/*.swift, target arm64-apple-ios17.0-macabi, Swift 6
#   catalyst-check.sh test [filter]      App + Tests as one executable, run with Swift Testing
set -eu
cd "$(dirname "$0")/.."
SDK=$(xcrun --show-sdk-path); IOS=$SDK/System/iOSSupport
DEV=/Library/Developer/CommandLineTools/Library/Developer
# A build folder per checkout, named by the checkout's path: two checkouts can run this at once.
OUT=${TMPDIR:-/tmp}/seder-notebook-catalyst-$(pwd -P | cksum | cut -d' ' -f1); mkdir -p "$OUT"
FLAGS="-parse-as-library -target arm64-apple-ios17.0-macabi -sdk $SDK -Fsystem $IOS/System/Library/Frameworks
  -I $IOS/usr/lib/swift -L $IOS/usr/lib/swift -swift-version 6 -default-isolation MainActor
  -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances
  -enable-upcoming-feature MemberImportVisibility -module-name SederNotebook
  -import-objc-header App/Guarded/DrawingReader.h"
case "${1:-typecheck}" in
typecheck)
  # shellcheck disable=SC2046,SC2086
  swiftc -typecheck -continue-building-after-errors $FLAGS $(find App -name '*.swift')
  echo "typecheck: ok" ;;
test)
  cat > "$OUT/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>study.seder.notebook.tests</string>
<key>CFBundleName</key><string>SederNotebookTests</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
  cat > "$OUT/Runner.swift" <<'SWIFT'
import Foundation
import Testing

@main struct Runner {
    static func main() async {
        // A window needs the Mac's app to be there, whichever test asks for one first.
        _ = (NSClassFromString("NSApplication") as? NSObject.Type)?.perform(NSSelectorFromString("sharedApplication"))
        let code: CInt = await Testing.__swiftPMEntryPoint()
        exit(code)
    }
}
SWIFT
  clang -target arm64-apple-ios17.0-macabi -isysroot "$SDK" -iframework "$IOS/System/Library/Frameworks" -fobjc-arc \
    -c App/Guarded/DrawingReader.m -o "$OUT/DrawingReader.o"
  # A build that fails must not leave the last build's tests to run and pass in its place.
  rm -f "$OUT/tests"
  # Four files at a time, and after the first build only what changed: each object has a place that stays.
  mkdir -p "$OUT/objects"
  { find App -name '*.swift' ! -name SederNotebookApp.swift; find Tests -name '*.swift'; echo "$OUT/Runner.swift"; } |
    python3 -c 'import json, sys
to = sys.argv[1] + "/objects/"
files = {"": {"swift-dependencies": to + "all.swiftdeps"}}
for path in sys.stdin.read().splitlines():
    name = to + path.replace("/", "_")
    files[path] = {"object": name + ".o", "swift-dependencies": name + ".swiftdeps"}
json.dump(files, open(sys.argv[1] + "/files.json", "w"))' "$OUT"
  built=0
  # shellcheck disable=SC2046,SC2086
  swiftc -Onone -incremental -enable-batch-mode -j 4 -output-file-map "$OUT/files.json" $FLAGS -F "$DEV/Frameworks" -L "$DEV/usr/lib" \
    -plugin-path /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
    -Xlinker -rpath -Xlinker "$DEV/Frameworks" -Xlinker -rpath -Xlinker "$DEV/usr/lib" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$OUT/Info.plist" \
    $(find App -name '*.swift' ! -name SederNotebookApp.swift) $(find Tests -name '*.swift') "$OUT/Runner.swift" "$OUT/DrawingReader.o" \
    -o "$OUT/tests" > "$OUT/build.log" 2>&1 || built=$?
  grep -v "is part of module 'SederNotebook'; ignoring import" "$OUT/build.log" | grep -v "@testable import SederNotebook" | grep -v '^ *| *`- warning' | grep -v '^ *[0-9]* |' | grep -v '^$' || true
  if [ "$built" -ne 0 ]; then
    echo "test: the build failed, no test was run" >&2
    exit "$built"
  fi
  shift
  "$OUT/tests" --testing-library swift-testing ${1:+--filter "$1"} ;;
esac
