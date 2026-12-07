#!/bin/sh
# Runs the model tests on macOS without Xcode (see Package.swift). Seconds, not a CI run.
# Tests that need UIKit are skipped here and run in CI on an iPad simulator.
dev=/Library/Developer/CommandLineTools/Library/Developer
exec swift test \
  -Xswiftc -F"$dev/Frameworks" -Xlinker -F"$dev/Frameworks" -Xlinker -rpath -Xlinker "$dev/Frameworks" \
  -Xlinker -L"$dev/usr/lib" -Xlinker -rpath -Xlinker "$dev/usr/lib" "$@"
