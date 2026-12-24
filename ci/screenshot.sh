#!/bin/bash
# Installs the simulator build on an iPad simulator and saves pictures of its screens to screenshots/.
# The first is the first launch of a new install: the library with the notebook to try the pen in,
# and the card that offers it. For the others the app makes sample notebooks and shows the screen
# named in SEDER_SAMPLE (see App/Launch.swift): the notebook opened on its second page, the
# library, the page strip after a jump, the page manager with two pages chosen, the paper of a
# page, the trash, the new-notebook sheet, the page alone, its bar and the pen tools put away,
# the pen and finger settings, what a tap on the save state opens, and the first page of the
# notebook the first launch made, and what is asked before a deck of slides comes in. Two are the page and the library with the iPad on
# its side: the app asks the system to turn the screen (SEDER_TURN), and the picture, which the
# simulator saves as the upright screen holds it, is turned back here.
# The last ones put the sample notebooks under subjects, so they come after every other: the
# library on one subject, a search in progress with a pinned notebook first, and two notebooks
# chosen with what can be done to them; then the lecture with its pages beside it, two of them
# marked with a ribbon. A long press's menu cannot be asked for from outside.
# Then the bar of writing tools, which pictures 2 and 14 show docked under the page, upright and
# on the iPad's side: docked over the page; each tool in hand with its choices open; with saved
# pens in it; in a window half an iPad wide, where the saved pens are behind its last key, and
# with that key's panel open; the small palette a squeeze of the pencil asks for; and the page
# with Apple's tray asked for in the settings, where the app's bar is not shown. The last two
# are the eraser in hand (the quick strip shows what it takes and its sizes) and the lasso in
# hand (no strip), with the iPad on its side.
# Then a page with typed text, a picture and a note among the writing: as it is; with the
# picture chosen, cropped, and chosen in a window half an iPad wide; with the list being typed;
# with the note chosen; while things are arranged; and with the page strip, on the iPad's side.
# Usage: ci/screenshot.sh <simulator-udid> [path-to-.app]
set -euo pipefail
UDID=$1
APP=${2:-build/Build/Products/Debug-iphonesimulator/SederNotebook.app}
BUNDLE=study.seder.notebook
mkdir -p screenshots
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryLevel 100 || true
# A new install: the unit tests ran in the app on this simulator, and left what they left.
xcrun simctl uninstall "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$UDID" "$APP"

# shoot <file> <seconds to wait> [screen] [turned]
shoot() {
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  SIMCTL_CHILD_SEDER_SAMPLE=${3:-} SIMCTL_CHILD_SEDER_TURN=${4:-} xcrun simctl launch "$UDID" "$BUNDLE"
  sleep "$2"
  xcrun simctl io "$UDID" screenshot "screenshots/$1.png"
  if [ -n "${4:-}" ]; then
    width=$(sips -g pixelWidth "screenshots/$1.png" | awk '/pixelWidth/ {print $2}')
    height=$(sips -g pixelHeight "screenshots/$1.png" | awk '/pixelHeight/ {print $2}')
    # Still taller than wide: saved as the upright screen holds it, so turned back to how it is seen.
    if [ "$width" -lt "$height" ]; then sips -r 270 "screenshots/$1.png" >/dev/null; fi
  fi
}

shoot 1-first-launch 6
shoot 2-notebook-page 7 notebook
shoot 3-library 5 library
shoot 4-page-strip 6 strip
shoot 5-page-manager 6 manager
shoot 6-paper 6 paper
shoot 7-trash 5 trash
shoot 8-new-notebook 6 new
shoot 9-focus 6 focus
shoot 10-settings 6 settings
shoot 11-save-details 7 saved
shoot 12-sample-notebook 7 start
shoot 13-import 7 import
shoot 14-notebook-page-turned 8 notebook turned
shoot 15-library-turned 7 library turned
shoot 16-subjects 5 subjects turned
shoot 17-search 5 search turned
shoot 18-notebooks-chosen 5 chosen turned
shoot 19-bookmarks 7 bookmarks turned
shoot 20-tools-top 7 tools-top
shoot 21-tools-ball-pen 8 tools-ballPen
shoot 22-tools-fountain-pen 8 tools-fountainPen
shoot 23-tools-pencil 8 tools-pencil
shoot 24-tools-highlighter 8 tools-highlighter
shoot 25-tools-eraser 8 tools-eraser
shoot 26-tools-saved-pens 7 tools-pens
shoot 27-tools-half-width 7 tools-half turned
shoot 28-tools-more 8 tools-more turned
shoot 29-tools-palette 8 tools-palette
shoot 30-apple-tray 7 tray
shoot 31-tools-eraser-in-hand 7 hand-eraser turned
shoot 32-tools-lasso-in-hand 7 hand-lasso turned
shoot 40-library-list 5 list turned
shoot 41-search-by-subject 5 search-subject
shoot 42-export 7 export
shoot 43-import-several 7 import-several
shoot 44-import-locked 7 import-locked
shoot 45-import-some-pages 7 import-some
shoot 46-import-into-a-notebook 7 import-into
shoot 50-things 7 things
shoot 51-things-picture-chosen 8 things-picture
shoot 52-things-picture-cropped 8 things-crop
shoot 53-things-text-typed 9 things-text
shoot 54-things-note-chosen 8 things-note turned
shoot 55-things-arranged 8 things-mode
shoot 56-things-page-strip 8 things-strip turned
shoot 57-things-half-width 8 things-half turned
