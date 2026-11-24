#!/bin/sh
# Prints the id of an available iPhone simulator, on the newest iOS.
set -eu
xcrun simctl list devices available --json | python3 -c '
import json, re, sys

best = None
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"iOS-(\d+)-(\d+)", runtime)
    phones = [d for d in devices if d["name"].startswith("iPhone")]
    if version and phones:
        key = tuple(map(int, version.groups()))
        if best is None or key > best[0]:
            best = (key, phones[0]["udid"])
if best is None:
    sys.exit("No iPhone simulator available")
print(best[1])
'
