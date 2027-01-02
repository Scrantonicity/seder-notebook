#!/bin/bash
# Installs the simulator build on an iPad simulator and saves pictures of its screens to screenshots/.
# For most of them the app makes sample notebooks and shows the screen
# named in SEDER_SAMPLE (see App/Launch.swift): the notebook opened on its second page, the
# library, the page strip after a jump, the page manager with two pages chosen, the paper of a
# page, the trash, the new-notebook sheet, the page alone, its bar and the pen tools put away,
# the settings, and what is asked before a deck of slides comes in.
# Every picture is of an upright iPad: only a test can turn it (UITests/SidewaysTests.swift).
# The last ones put the sample notebooks under subjects, so they come after every other: the
# library on one subject, a search in progress with a pinned notebook first, and two notebooks
# chosen with what can be done to them; then the lecture with its pages beside it, two of them
# marked with a ribbon. A long press's menu cannot be asked for from outside.
# Then the bar of writing tools, which picture 2 shows docked under the page: docked over the page; each tool in hand with its choices open; with saved
# pens in it; in a window half an iPad wide, where the saved pens are behind its last key, and
# with that key's panel open; the small palette a squeeze of the pencil asks for; and the page
# with Apple's tray asked for in the settings, where the app's bar is not shown. The last two
# are the eraser in hand (the quick strip shows what it takes and its sizes) and the lasso in
# hand (no strip).
# Then a page with typed text, a picture and a note among the writing: as it is; with the
# picture chosen, cropped, and chosen in a window half an iPad wide; with the list being typed;
# with the note chosen; while things are arranged; and with the page strip.
# Then a page of figures, lines that hold on to them and strips of tape: as it is; with a figure
# and with a line chosen; the choices of the figures, of the tape and of the laser; the list the
# bar is arranged in; every strip open; a strip chosen; half an iPad wide; and the page strip.
# Then the papers: the templates, the papers at the foot of an empty page, the covers, pages of
# forms, a new diary, its year, a month, a week and a day, and the library with covers.
# Pictures 120 to 129 are of what keeps the notebooks and of the library's later parts: earlier
# versions, the copy of everything, subjects inside a subject, a subject's colour and picture,
# today's lessons and their settings, what takes room, little room left, what is known of a
# notebook, and one behind its password.
# Last, typed text: a page of its styles and formulas, the same while it is typed, on the full width
# and on half of it; a table, code and a graph; a cell and code while they are typed; and the
# screens that make a graph, a formula and a table, and that read English handwriting.
# After it, taking hold of things: a loop around figures and writing, held at its end and once it
# chose, also half an iPad wide; ink alone chosen; a figure's points; a box drawn in ink and
# filled; and the ring of the eraser.
# Pictures 170 to 178 are of how notebooks are shown: two beside each other, one notebook on two of
# its pages, one above the other, the tabs, and the list of notebooks over the page.
# Pictures 160 to 169 are of a board: all of it on the screen; away from what is on it, with the way
# back; on lines and on nothing; half an iPad wide; a box that a tap put beside another; one
# spread too far for a screen; an empty one; and the library with the boards in it.
# Pictures 190 to 196 are of files on their way in and out; the pages made of the office files
# in Tests/Files are beside them, written by Tests/OfficeTests.swift.
# Pictures 210 to 217 are of typing: an empty page with the caret on it; a text that went over the
# page's end; tasks and bullets, on the full width and on half of it; two typed lines in a loop; a
# box with marks in it, also on dark paper; and a table with the handles of a row and a column.
# Picture 218 is of the question to who writes with no pencil the iPad knows; 222 and 223 of the pencil's own menu
# with its slider of widths, and with the pages of colours open. Pictures 224 to 227 are of the rows of the ball pen and of
# the eraser in the dark and with very large words.
# Pictures 300 to 319 are of the first opening: its screens with and without a platform, the courses of a
# school, long names and fourteen notebooks; also in the dark, a third of an iPad wide and with very large words.
# Pictures 340 to 349 are of the way to a second notebook: the key at the top, the list that asks which one, also
# in the dark and with very large words, the two of them, and the list in a window half an iPad wide.
# Pictures 361 to 369 are of a course's file that has no PDF: what each file that did not open says, in the
# course, on the first screen and beside a date. The pages made of one are written by Tests/CoursePagesTests.swift.
# Pictures 400 to 405 are of the study timer: setting it up, its card over the page, the card open, when a
# round has just ended, with very large words and in the dark.
# Pictures 470 to 490 are of an assignment: its card on the first screen, its notebook, its file before and after
# it goes out, and the same in a narrow window, in the dark and with the largest words.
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

# shoot <file> <seconds to wait> [screen] [settings as launch arguments...]
# With SHOTS set, a pattern of names, the others are passed over.
shoot() {
  [[ -z ${SHOTS:-} || $1 =~ $SHOTS ]] || return 0
  xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
  SIMCTL_CHILD_SEDER_SAMPLE=${3:-} xcrun simctl launch "$UDID" "$BUNDLE" "${@:4}"
  sleep "$(($2 < 12 ? 12 : $2))" # a slow machine is still opening the app after nine
  xcrun simctl io "$UDID" screenshot "screenshots/$1.png"
  # A small file is a screen with nothing on it yet: again, a little later.
  for _ in 1 2 3 4; do
    [[ $(stat -f %z "screenshots/$1.png") -lt 150000 ]] || break
    # Where the app stands while its screen is empty, once: beside the picture.
    [[ -e screenshots/$1.txt ]] || sample "$(pgrep -n SederNotebook)" 3 -file "screenshots/$1.txt" >/dev/null 2>&1 || echo "$1: empty, and no app to ask"
    sleep 6
    xcrun simctl io "$UDID" screenshot "screenshots/$1.png"
  done
  # A picture of the iPad's own screen is a slow start, or an app that fell: say which.
  if ! pgrep -x SederNotebook >/dev/null; then
    echo "::error::$1: the app is not running"
    cp ~/Library/Logs/DiagnosticReports/SederNotebook* screenshots/ 2>/dev/null || true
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
shoot 13-import 12 import
shoot 16-subjects 5 subjects
shoot 17-search 5 search
shoot 18-notebooks-chosen 5 chosen
shoot 19-bookmarks 7 bookmarks
shoot 20-tools-top 7 tools-top
shoot 21-tools-ball-pen 8 tools-ballPen
shoot 22-tools-fountain-pen 8 tools-fountainPen
shoot 23-tools-pencil 8 tools-pencil
shoot 24-tools-highlighter 8 tools-highlighter
shoot 25-tools-eraser 8 tools-eraser
shoot 26-tools-saved-pens 7 tools-pens
shoot 27-tools-half-width 7 tools-half
shoot 28-tools-more 8 tools-more
shoot 29-tools-palette 8 tools-palette
shoot 30-apple-tray 7 tray
shoot 31-tools-eraser-in-hand 7 hand-eraser
shoot 32-tools-lasso-in-hand 7 hand-lasso
shoot 40-library-list 5 list
shoot 41-search-by-subject 5 search-subject
shoot 42-export 7 export
shoot 43-import-several 12 import-several
shoot 44-import-locked 7 import-locked
shoot 45-import-some-pages 7 import-some
shoot 46-import-into-a-notebook 12 import-into
shoot 50-things 7 things
shoot 51-things-picture-chosen 8 things-picture
shoot 52-things-picture-cropped 8 things-crop
shoot 53-things-text-typed 9 things-text
shoot 54-things-note-chosen 8 things-note
shoot 55-things-arranged 8 things-mode
shoot 56-things-page-strip 8 things-strip
shoot 57-things-half-width 8 things-half
shoot 80-sound-record 8 sound-record
shoot 81-sound-player 8 sound-player
shoot 82-sound-half-width 8 sound-half
shoot 83-sound-list 8 sound-list
shoot 84-sound-clip 8 sound-clip
shoot 85-sound-words 8 sound-words
shoot 60-find 9 find
shoot 61-find-nothing 9 find-none
shoot 62-contents 8 contents
shoot 63-one-page 8 one-page
shoot 64-paper-turned 8 paper
shoot 65-page-manager-turned 8 manager
shoot 66-settings-turned 7 settings
shoot 67-new-notebook-turned 7 new
shoot 70-window 8 window
shoot 72-window-half-width 8 window-half
shoot 73-window-left-to-right 8 window-right
shoot 74-window-next-line 8 window-on
shoot 33-figures 8 figures
shoot 34-figure-chosen 8 figures-chosen
shoot 35-line-chosen 8 figures-line
shoot 36-tools-shapes 8 tools-shapes
shoot 37-tools-tape 8 tools-tape
shoot 38-tools-laser 8 tools-laser
shoot 39-tools-order 8 order
shoot 90-tape-open 8 figures-open
shoot 91-tape-chosen 8 figures-tape
shoot 92-figures-half-width 8 figures-half
shoot 93-figures-page-strip 8 figures-strip
shoot 94-hand 8 hand-hand
shoot 110-templates 8 templates
shoot 112-cover 8 cover
shoot 113-forms 8 forms
shoot 114-diary-new 8 diary
shoot 115-diary-year 9 diary-year
shoot 116-diary-month 9 diary-month
shoot 117-diary-week 9 diary-week
shoot 118-diary-day 9 diary-day
shoot 119-covers 9 covers
shoot 120-history 8 history
shoot 121-copies 8 copies
shoot 122-inner-subjects 7 inner
shoot 123-subject-sheet 8 subject-sheet
shoot 124-lessons 7 lessons
shoot 125-lessons-settings 8 lessons-settings
shoot 126-storage 8 storage
shoot 127-low-room 7 low-room
shoot 128-notebook-details 8 details
shoot 129-locked-notebook 7 locked
shoot 100-words 8 words
shoot 101-words-text-typed 9 words-text
shoot 102-words-half-width 9 words-half
shoot 103-words-blocks 8 words-blocks
shoot 104-words-cell-typed 9 words-cell
shoot 105-words-code-typed 9 words-code
shoot 106-words-graph-changed 9 words-graph
shoot 107-words-formula 9 words-formula
shoot 108-words-table 9 words-table
shoot 109-words-handwriting 10 words-hand
shoot 130-lasso-loop 8 figures-lasso-loop
shoot 131-lasso-chosen 8 figures-lasso
shoot 132-lasso-half-width 8 figures-lasso-half
shoot 133-lasso-ink 8 lasso-ink
shoot 134-figure-points 8 figures-lasso-points
shoot 135-ink-filled 8 lasso-fill
shoot 136-eraser-ring 8 lasso-eraser
shoot 137-pictures 8 media
shoot 138-picture-chosen 8 media-chosen
shoot 139-picture-half-width 8 media-half
shoot 140-picture-look 9 media-look
shoot 141-picture-as-ink 10 media-ink
shoot 142-pictures-order 9 media-order
shoot 143-link 8 media-link
shoot 144-stickers 10 media-stickers
shoot 145-stickers-half-width 10 media-stickers-half
shoot 146-sticker-made 10 media-sticker
shoot 147-sound-tuned 10 sound-tone
shoot 148-text-round-picture 8 media-flow
shoot 170-two-notebooks 9 split
shoot 171-one-notebook-twice 9 split-same
shoot 172-one-above-the-other 9 split-column
shoot 173-tabs 8 tabs
shoot 174-list-of-notebooks 8 switcher
shoot 175-night 8 night
shoot 176-reading-only 8 reading
shoot 177-typed-text-only 9 words-only
shoot 178-page-for-an-audience 9 showing
shoot 150-ruler 8 ruler-on
shoot 151-ruler-angle 8 ruler-angle
shoot 152-measuring 8 ruler-measure
shoot 153-measuring-half-width 8 ruler-measure-half
shoot 154-pencil-arc 8 ruler-arc
shoot 155-hover-eraser 8 ruler-hover
shoot 156-bar-at-the-right 8 ruler-bar-right
shoot 157-bar-at-the-left-half-width 8 ruler-bar-left-half
shoot 158-bar-second-page 8 ruler-bar-page
shoot 159-two-pens-in-the-order 9 ruler-order
export SIMCTL_CHILD_SEDER_FILES="$PWD/Tests/Files/lecture.docx:$PWD/Tests/Files/slides.pptx:$PWD/Tests/Files/grades.xlsx"
shoot 190-office-files-in 12 import-files
shoot 191-notebook-as-a-file 7 export -export.kind notebook
folder="$(mktemp -d)/מיקרו כלכלה"
mkdir -p "$folder/תרגולים"
cp Tests/Files/lecture.docx "$folder/הרצאה 1.docx"
cp Tests/Files/slides.pptx "$folder/הרצאה 2.pptx"
for n in 1 2 3 4 5 6; do cp Tests/Files/notes.rtf "$folder/תרגולים/תרגול $n.rtf"; done
export SIMCTL_CHILD_SEDER_FILES="$folder"
shoot 192-folder-in 15 import-files
export SIMCTL_CHILD_SEDER_FILES="$PWD/Tests/Files/summary.md"
shoot 193-markdown-in 10 import-files
shoot 194-text-out 7 export -export.kind text
shoot 195-pdf-with-a-border 7 export -export.kind pdf -export.edges YES
shoot 196-copies-kept 8 copies -copy.place Notes
unset SIMCTL_CHILD_SEDER_FILES
shoot 179-new-subject 8 new-subject
shoot 180-settings-writing 7 settings-writing
# The library and its first screen with sixty notebooks and the longest names: as it is, in the dark, and with very large
# words, and then the settings and the new subject with such words.
shoot 181-library-full 9 many
shoot 188-home-full 7 home
xcrun simctl ui "$UDID" appearance dark
shoot 182-library-full-dark 7 many
shoot 189-home-full-dark 7 home
shoot 183-new-subject-dark 8 new-subject
shoot 224-tools-ball-pen-dark 8 tools-ballPen
shoot 225-tools-eraser-dark 7 hand-eraser
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-large
shoot 184-library-large-words 7 many
shoot 190-home-large-words 7 home
shoot 185-settings-large-words 7 settings
shoot 186-new-subject-large-words 8 new-subject
shoot 226-tools-ball-pen-large-words 8 tools-ballPen
shoot 227-tools-eraser-large-words 7 hand-eraser
xcrun simctl ui "$UDID" content_size large
# A new install again, with nothing in it.
xcrun simctl uninstall "$UDID" "$BUNDLE"
xcrun simctl install "$UDID" "$APP"
shoot 187-library-empty 6 none
shoot 206-home-half-width 7 home-half
shoot 160-board 9 board
shoot 161-board-away 9 board-away
shoot 162-board-lines 9 board-lines
shoot 163-board-plain 9 board-plain
shoot 164-board-half-width 9 board-half
shoot 165-board-box-joined 9 board-joined
shoot 166-board-spread 10 board-spread
shoot 167-board-new 8 board-new
shoot 169-board-in-library 8 board-library
shoot 200-sound-without-words 8 sound-wordless
shoot 201-find-kinds 9 find-kinds
shoot 202-find-heard 10 find-heard
shoot 203-lesson-new 7 lesson-new
shoot 204-lessons-link 8 lessons-link
shoot 205-copying 6 copying
shoot 210-typing-starts 9 typed-start
shoot 211-typing-over-the-page 10 typed-over
shoot 212-typing-lists 9 typed-lists
shoot 213-typing-half-width 9 typed-half
shoot 214-typed-lines-in-a-loop 10 typed-lasso
shoot 215-text-box-marks 9 typed-box
shoot 216-text-box-marks-night 9 typed-night
shoot 217-table-handles 9 typed-table
shoot 218-no-pencil 8 what-writes
shoot 219-fresh-page 9 fresh
shoot 220-backup-offered 7 backup
shoot 221-low-room-on-a-page 8 low-room-page
shoot 222-pencil-menu-width 8 tools-palette-width
shoot 223-pencil-menu-colours 8 tools-palette-colours
shoot 391-pencil-menu-kinds 8 tools-palette-kinds
shoot 392-pencil-menu-slider 8 tools-palette-slider
shoot 393-pencil-menu-marker 8 tools-palette-marker
shoot 394-pencil-menu-row 8 tools-palette-row
shoot 395-pencil-menu-eraser 8 tools-palette-eraser
shoot 396-pencil-menu-lasso 8 tools-palette-lasso
shoot 397-pencil-menu-corner 8 tools-palette-corner
shoot 230-move-in 8 move-in
shoot 231-calendar-offered 7 calendar-offered
shoot 232-settings-typing 20 settings-typing
shoot 233-dates 8 dates
shoot 234-syllabus 9 syllabus
shoot 240-backup-behind 7 backup-behind
shoot 241-crashed 7 crashed
shoot 242-report 8 report
shoot 243-backup-in-cloud 8 backup-cloud
shoot 244-copies-in-cloud 9 copies-cloud
shoot 246-about 8 about
shoot 320-pen-pressure 9 pressure
# The learning platform, with a made-up student of a made-up one: the settings before it is connected, connected, and when
# the student has to sign in again; the first screen and the page of a course, also in the dark, with very large words and
# at half the screen's width; a course with no files; and a day with no lessons.
shoot 260-platform-off 7 platform-off
shoot 261-platform-on 7 platform-on
shoot 262-platform-again 7 platform-again
shoot 263-platform-home 8 platform-home
shoot 264-platform-course 8 platform-course
shoot 265-platform-files 8 platform-files
shoot 268-platform-half 8 platform-half
shoot 269-platform-bare 7 platform-bare
shoot 270-platform-quiet 7 platform-quiet
shoot 271-platform-evening 8 platform-evening
xcrun simctl ui "$UDID" appearance dark
shoot 266-platform-home-dark 8 platform-home
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-large
shoot 267-platform-home-large-words 8 platform-home
xcrun simctl ui "$UDID" content_size large
shoot 300-opening-start 7 opening-start
shoot 301-opening-platform 7 platform-opening
shoot 302-opening-place 7 opening-place
shoot 303-opening-fields 7 opening-fields
shoot 304-opening-courses 7 opening-courses
shoot 305-opening-ready 7 opening-ready
shoot 306-opening-school 7 opening-school
shoot 307-opening-long 7 opening-long
shoot 308-opening-many 7 opening-many
shoot 309-opening-connected 8 platform-opened
shoot 310-opening-home 7 opening-home
# The first page after it: one thing to try, and what is said once it was done.
shoot 318-try 9 try
shoot 319-try-done 9 try-done
shoot 311-opening-third-start 7 opening-third-start
shoot 312-opening-third-courses 7 opening-third-courses
shoot 313-opening-third-ready 7 opening-third-ready
xcrun simctl ui "$UDID" appearance dark
shoot 314-opening-dark-start 7 platform-opening
shoot 315-opening-dark-ready 7 opening-ready
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 316-opening-large-start 7 platform-opening
shoot 317-opening-large-courses 7 opening-courses
xcrun simctl ui "$UDID" content_size large
# A question from the platform, to solve by hand.
shoot 330-ask 8 platform-ask
shoot 331-ask-half 8 platform-ask-half
shoot 332-ask-failed 8 platform-ask-failed
shoot 333-ask-page 9 platform-ask-page
shoot 334-ask-mark 9 platform-ask-mark
xcrun simctl ui "$UDID" appearance dark
shoot 335-ask-dark 8 platform-ask
shoot 336-ask-page-dark 9 platform-ask-page
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-large
shoot 337-ask-large-words 8 platform-ask-half
shoot 338-hand-large-words 9 platform-hand-newer
xcrun simctl ui "$UDID" content_size large
# Its page, handed back.
shoot 410-hand 9 platform-hand
shoot 411-hand-sending 9 platform-hand-sending
shoot 412-hand-sent 9 platform-hand-sent
shoot 413-hand-changed 9 platform-hand-changed
shoot 414-hand-offline 9 platform-hand-offline
shoot 415-hand-consent 9 platform-hand-consent
shoot 416-hand-newer 9 platform-hand-newer
shoot 418-hand-many 9 platform-hand-many
xcrun simctl ui "$UDID" appearance dark
shoot 417-hand-dark 9 platform-hand-changed
xcrun simctl ui "$UDID" appearance light

# An assignment, from its card to the mark. Each is opened and solved on the way, so it takes longer.
shoot 470-assign-home 14 platform-assign
shoot 471-assign-home-half 14 platform-assign-half
shoot 472-assign-home-locked 14 platform-assign-locked
shoot 473-assign-solve 14 platform-assign-solve
shoot 474-assign-solve-half 14 platform-assign-solve-half
shoot 475-assign-changed 14 platform-assign-changed
shoot 476-assign-sheet 16 platform-assign-sheet
shoot 477-assign-sheet-again 16 platform-assign-again
shoot 478-assign-sheet-marked 16 platform-assign-marked
shoot 479-assign-sheet-trouble 16 platform-assign-trouble
shoot 480-assign-after 16 platform-assign-after
xcrun simctl ui "$UDID" appearance dark
shoot 481-assign-home-dark 14 platform-assign
shoot 482-assign-changed-dark 14 platform-assign-changed
shoot 483-assign-sheet-dark 16 platform-assign-sheet
shoot 484-assign-after-dark 16 platform-assign-after
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 485-assign-home-large 14 platform-assign
shoot 486-assign-changed-large 14 platform-assign-changed
shoot 487-assign-sheet-large 16 platform-assign-sheet
shoot 488-assign-after-large 16 platform-assign-after
shoot 489-assign-home-half-large 14 platform-assign-half
shoot 490-assign-sheet-trouble-large 16 platform-assign-trouble
xcrun simctl ui "$UDID" content_size large
shoot 370-course-site 9 course-site
export SIMCTL_CHILD_SEDER_FAILED=files
shoot 361-file-failed 12 platform-course
shoot 362-file-failed-home 12 platform-home
shoot 363-file-failed-half 12 platform-half
SIMCTL_CHILD_SEDER_FAILED=date shoot 364-file-failed-date 12 platform-course
xcrun simctl ui "$UDID" appearance dark
shoot 366-file-failed-dark 12 platform-course
shoot 367-file-failed-home-dark 12 platform-home
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 368-file-failed-large-words 12 platform-course
shoot 369-file-failed-home-large-words 12 platform-home
xcrun simctl ui "$UDID" content_size large
unset SIMCTL_CHILD_SEDER_FAILED
# The pen: the row with its three feels, and letters by each of them.
shoot 371-pen-choice 7 settings-writing
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 372-pen-choice-large-words 7 settings-writing
xcrun simctl ui "$UDID" content_size large
shoot 374-pens-calm 8 pens -input.penCurve last
shoot 375-pens-balanced 8 pens -input.penCurve new
shoot 376-pens-bold 8 pens -input.penCurve strong
xcrun simctl ui "$UDID" appearance dark
shoot 373-pen-choice-dark 7 settings-writing
shoot 377-pens-dark 8 pens
xcrun simctl ui "$UDID" appearance light
# The way to a second notebook.
shoot 340-beside-key 7 notebook
shoot 341-beside-list 8 beside
shoot 342-beside-two 9 split-column
shoot 343-beside-half-width 8 beside-half
xcrun simctl ui "$UDID" appearance dark
shoot 344-beside-dark 8 beside
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 345-beside-large 8 beside
xcrun simctl ui "$UDID" content_size large
# Files that stay out, each with its reason: beside good ones in a folder, and alone. The waits are long: a slow machine opens three office files in more than fifteen seconds.
mix="$(mktemp -d)/סטטיסטיקה"
mkdir -p "$mix"
cp Tests/Files/lecture.docx "$mix/הרצאה 1.docx"
cp Tests/Files/slides.pptx "$mix/הרצאה 2.pptx"
cp Tests/Files/notes.rtf "$mix/תרגול 1.rtf"
{ printf '\320\317\021\340'; head -c 508 /dev/zero; printf EncryptedPackage | iconv -f ascii -t utf-16le; head -c 480 /dev/zero; } > "$mix/מבחן 2025 final.docx"
cp "$mix/מבחן 2025 final.docx" "$mix/נוסחאות.xlsx"
dd if=/dev/null of="$mix/ספר הקורס.pptx" bs=1 seek=300000001 2>/dev/null # its size, and no room taken
printf x > "$mix/Lecture 3.mp4"
export SIMCTL_CHILD_SEDER_FILES="$mix"
shoot 350-files-that-stay-out 45 import-files
xcrun simctl ui "$UDID" appearance dark
shoot 352-files-that-stay-out-dark 45 import-files
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 353-files-that-stay-out-large 45 import-files
xcrun simctl ui "$UDID" content_size large
export SIMCTL_CHILD_SEDER_FILES="$mix/מבחן 2025 final.docx"
shoot 351-one-locked-file 30 import-files
rm "$mix"/הרצאה* "$mix"/תרגול*
export SIMCTL_CHILD_SEDER_FILES="$mix"
shoot 354-none-came-in 45 import-files
unset SIMCTL_CHILD_SEDER_FILES
# Everything as files for other apps: its row in the settings, the screen, the middle, and an end with what did not go out.
shoot 382-take-out-row 8 settings
export SIMCTL_CHILD_SEDER_TAKE_OUT=start
shoot 383-take-out 20 settings
export SIMCTL_CHILD_SEDER_TAKE_OUT=narrow
shoot 384-take-out-narrow 30 settings
export SIMCTL_CHILD_SEDER_TAKE_OUT=going
shoot 386-take-out-going 14 settings
export SIMCTL_CHILD_SEDER_TAKE_OUT=done
shoot 387-take-out-done 20 settings
export SIMCTL_CHILD_SEDER_TAKE_OUT=start
xcrun simctl ui "$UDID" appearance dark
shoot 385-take-out-dark 20 settings
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 388-take-out-large 9 settings
xcrun simctl ui "$UDID" content_size large
unset SIMCTL_CHILD_SEDER_TAKE_OUT
# An empty library with the card that brings notebooks in, on a new install, and what is said at the end of an import.
xcrun simctl uninstall "$UDID" "$BUNDLE"
xcrun simctl install "$UDID" "$APP"
shoot 355-empty-library 7 none
shoot 356-empty-library-820 7 none-820
shoot 357-empty-library-590 7 none-590
xcrun simctl ui "$UDID" appearance dark
shoot 358-empty-library-dark 7 none
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 381-empty-library-large 7 none
xcrun simctl ui "$UDID" content_size large
shoot 359-import-end 12 import-end
shoot 360-import-end-one-row 12 import-end-one
# The sheet while many files come in, and the library after the app was closed in the middle of that.
shoot 389-import-going 12 import-going
shoot 390-import-cut 12 import-cut
# The study timer, over the sample notebooks: they are made on a new install only.
xcrun simctl uninstall "$UDID" "$BUNDLE"
xcrun simctl install "$UDID" "$APP"
shoot 400-timer-setup 8 timer-setup
shoot 401-timer-card 8 timer-card
shoot 402-timer-open 30 timer-open
shoot 403-timer-break 14 timer-break
xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
shoot 404-timer-large 10 timer-break
xcrun simctl ui "$UDID" content_size large
xcrun simctl ui "$UDID" appearance dark
shoot 405-timer-dark 8 timer-open
xcrun simctl ui "$UDID" appearance light
