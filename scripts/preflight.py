#!/usr/bin/env python3
"""Check a built .app against the rules App Store delivery enforces.

Every check here exists because the alternative is finding out by email, an
hour after the upload, with the build already rejected. The two that started
this file:

  ITMS-90474  iPad in the device family without all four orientations
  ITMS-90683  the HealthKit entitlement without both purpose strings

Usage:
    scripts/preflight.py path/to/App.app
"""

from __future__ import annotations

import plistlib
import subprocess
import sys
from pathlib import Path

# entitlement -> Info.plist keys it obliges you to explain
PURPOSE_STRINGS = {
    "com.apple.developer.healthkit": [
        "NSHealthShareUsageDescription",
        "NSHealthUpdateUsageDescription",
    ],
}

ALL_ORIENTATIONS = {
    "UIInterfaceOrientationPortrait",
    "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight",
}


def read_plist(path: Path) -> dict:
    """Read a plist in any of the three shapes a bundle can hold it.

    Compiled .strings files are binary plists, loose ones are UTF-16 text, and
    plutil handles both; plistlib only handles the first.
    """
    result = subprocess.run(
        ["plutil", "-convert", "xml1", "-o", "-", str(path)],
        capture_output=True,
    )
    if result.returncode != 0:
        raise ValueError(result.stderr.decode().strip())
    return plistlib.loads(result.stdout)


def entitlements(app: Path) -> dict:
    result = subprocess.run(
        ["codesign", "-d", "--entitlements", ":-", str(app)],
        capture_output=True,
    )
    if result.returncode != 0 or not result.stdout:
        return {}
    try:
        return plistlib.loads(result.stdout)
    except plistlib.InvalidFileException:
        return {}


def check(app: Path) -> list[str]:
    problems: list[str] = []
    info = read_plist(app / "Info.plist")

    # ITMS-90474
    families = str(info.get("UIDeviceFamily", ""))
    if "2" in families:
        ipad = set(info.get("UISupportedInterfaceOrientations~ipad", []))
        missing = ALL_ORIENTATIONS - ipad
        if missing:
            problems.append(
                "ITMS-90474: the bundle targets iPad, so "
                f"UISupportedInterfaceOrientations~ipad needs {', '.join(sorted(missing))}"
            )
    if not info.get("UISupportedInterfaceOrientations"):
        problems.append("UISupportedInterfaceOrientations is empty")

    # ITMS-90683
    granted = entitlements(app)
    for entitlement, keys in PURPOSE_STRINGS.items():
        if entitlement not in granted:
            continue
        for key in keys:
            if not info.get(key):
                problems.append(f"ITMS-90683: {entitlement} is granted, so {key} must be present")

    # Xcode writes the name at the top level and again inside CFBundleIcons;
    # either one is enough for the icon to appear.
    primary = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    if not info.get("CFBundleIconName") and not primary.get("CFBundleIconName"):
        problems.append("CFBundleIconName is missing; the icon will not appear")
    if not (app / "Assets.car").exists():
        problems.append("Assets.car is missing; the asset catalog did not compile in")

    # Answered here, or answered by hand for every single upload.
    if "ITSAppUsesNonExemptEncryption" not in info:
        problems.append("ITSAppUsesNonExemptEncryption is missing; every build waits on Missing Compliance")

    for key in ("CFBundleShortVersionString", "CFBundleVersion", "CFBundleIdentifier"):
        if not info.get(key):
            problems.append(f"{key} is empty")

    # An empty UILaunchScreen dict is the modern, correct value, and it is falsy.
    if "UILaunchScreen" not in info and not info.get("UILaunchStoryboardName"):
        problems.append("no launch screen; the app will letterbox")

    # A background identifier the scheduler does not know about fails silently
    # at runtime, which is the worst way for it to fail.
    declared = set(info.get("BGTaskSchedulerPermittedIdentifiers", []))
    used = subprocess.run(
        ["grep", "-rho", r'com\.[a-z0-9.]*\.export', "Sources"],
        capture_output=True, text=True,
    ).stdout.split()
    for identifier in set(used):
        if identifier not in declared:
            problems.append(f"{identifier} is registered in code but not in BGTaskSchedulerPermittedIdentifiers")

    # A purpose string shown in English to a Russian speaker is a bug the
    # delivery check will never catch.
    base_keys = [k for k in info if k.startswith("NS") and k.endswith("UsageDescription")]
    for lproj in sorted(app.glob("*.lproj")):
        strings = lproj / "InfoPlist.strings"
        if not strings.exists():
            problems.append(f"{lproj.name} has no InfoPlist.strings")
            continue
        try:
            localized = read_plist(strings)
        except (ValueError, plistlib.InvalidFileException) as error:
            problems.append(f"{lproj.name}/InfoPlist.strings is not readable: {error}")
            continue
        for key in base_keys:
            if key not in localized:
                problems.append(f"{lproj.name} is missing {key}")

    return problems


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    app = Path(sys.argv[1])
    if not (app / "Info.plist").exists():
        print(f"{app} is not an app bundle", file=sys.stderr)
        return 2

    problems = check(app)
    if problems:
        print(f"[preflight] {len(problems)} problem(s) in {app.name}:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1
    print(f"[preflight] {app.name} is ready to upload")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
