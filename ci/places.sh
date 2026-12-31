#!/bin/sh
# Which lines of code a stop that the app noted (App/CrashWatch.swift) was in, from the symbols its
# TestFlight build kept. The build is the number in the parentheses of the note's version.
#
#   places.sh 21 "exception 6 code 1 signal 5 SederNotebook+7702024 SederNotebook+7700604"
#   places.sh <a .dSYM> "..."
set -eu
from=$1; shift
if [ ! -d "$from" ]; then
  to=$(mktemp -d); trap 'rm -rf "$to"' EXIT
  gh run download -n "symbols-$from" -D "$to/SederNotebook.app.dSYM"
  from=$to/SederNotebook.app.dSYM
fi
for place in $(echo "$*" | grep -oE 'SederNotebook\+[0-9]+'); do
  echo "$place"
  atos -i -arch arm64 -o "$from/Contents/Resources/DWARF/SederNotebook" -l 0x100000000 "$(printf '0x%x' $((0x100000000 + ${place#*+})))" | sed 's/^/    /'
done
