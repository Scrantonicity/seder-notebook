#!/bin/bash
# Installs the simulator build on an iPad simulator and saves two screenshots to screenshots/:
# the library on first launch, and a sample notebook opened on its second page (SEDER_SAMPLE=1, see LibraryView).
# Usage: ci/screenshot.sh <simulator-udid> [path-to-.app]
set -euo pipefail
UDID=$1
APP=${2:-build/Build/Products/Debug-iphonesimulator/SederNotebook.app}
BUNDLE=study.seder.notebook
mkdir -p screenshots
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryLevel 100 || true
xcrun simctl install "$UDID" "$APP"

xcrun simctl launch "$UDID" "$BUNDLE"
sleep 5
xcrun simctl io "$UDID" screenshot screenshots/1-library-empty.png
xcrun simctl terminate "$UDID" "$BUNDLE"

SIMCTL_CHILD_SEDER_SAMPLE=1 xcrun simctl launch "$UDID" "$BUNDLE"
sleep 6
xcrun simctl io "$UDID" screenshot screenshots/2-notebook-page.png
