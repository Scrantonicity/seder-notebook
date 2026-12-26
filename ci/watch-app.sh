#!/bin/bash
# What the app under test and the simulator's graphics host hold, every ten seconds: open files,
# ports, threads, memory. For finding what runs out before the graphics layer stops the tests.
launchctl limit maxfiles
last=0
while sleep 10; do
  for p in $(pgrep -x SederNotebook; pgrep -f MTLSimDriverHost); do
    files=$(lsof -nP -p "$p" 2>/dev/null | awk 'NR>1 { k[$5]++; if ($4 ~ /^[0-9]/) t++ } END { printf "fds=%d", t; for (i in k) printf " %s=%d", i, k[i] }')
    ports=$(sudo -n lsmp -p "$p" 2>/dev/null | grep -E '^total' | tail -1 | tr -s ' ')
    echo "$(date -u +%T) $(ps -o comm= -p "$p" | xargs basename) $p rss=$(ps -o rss= -p "$p" | tr -d ' ') threads=$(($(ps -M -p "$p" | wc -l) - 1)) $files | ports $ports"
  done
  if (( SECONDS - last > 90 )); then
    last=$SECONDS
    p=$(pgrep -n -x SederNotebook) && { echo "$(date -u +%T) regions of $p"; vmmap -summary "$p" 2>/dev/null | grep -E '^(Physical footprint|IOSurface|IOAccelerator|CG image|CoreAnimation|MALLOC_LARGE |Memory Tag|shared memory|mapped file|VM_ALLOCATE|Stack |TOTAL)'; vm_stat | sed -n '2,4p'; }
  fi
done
