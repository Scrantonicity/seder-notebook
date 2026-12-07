#!/bin/bash
# Prints the UDID of an available iPad simulator on the newest iOS runtime of this machine.
set -euo pipefail
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
devices = json.load(sys.stdin)["devices"]
runtimes = sorted((k for k in devices if ".iOS-" in k), key=lambda k: [int(n) for n in re.findall(r"\d+", k)])
for runtime in reversed(runtimes):
    ipads = [d for d in devices[runtime] if d["name"].startswith("iPad")]
    preferred = [d for d in ipads if "Air" in d["name"]] or ipads
    if preferred:
        print(preferred[0]["udid"])
        sys.exit(0)
sys.exit("no iPad simulator found")
'
