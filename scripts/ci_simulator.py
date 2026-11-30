#!/usr/bin/env python3
"""Print the UDID of a simulator this app can actually run on.

A CI image carries runtimes older than the app's deployment target, and a
simulator on one of those is not an eligible destination — `xcodebuild` answers
with a wall of alternatives and exit code 70. Naming a device instead ties the
workflow to a list that changes with the image. So: the newest iOS runtime
present, and the first iPhone in it.

Usage:
    scripts/ci_simulator.py [minimum-ios-version]
"""

from __future__ import annotations

import json
import re
import subprocess
import sys


def version(runtime: str) -> tuple[int, ...]:
    match = re.search(r"iOS-([\d-]+)$", runtime)
    return tuple(int(p) for p in match.group(1).split("-")) if match else ()


def main() -> int:
    minimum = tuple(int(p) for p in (sys.argv[1] if len(sys.argv) > 1 else "26").split("."))
    listing = json.loads(subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "--json"],
        capture_output=True, text=True, check=True,
    ).stdout)["devices"]

    runtimes = sorted(
        (version(name), name) for name in listing if version(name) >= minimum
    )
    for _, name in reversed(runtimes):
        for device in listing[name]:
            if "iPhone" in device["name"]:
                print(device["udid"])
                return 0

    print(f"no iPhone simulator on iOS {'.'.join(map(str, minimum))} or newer", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
