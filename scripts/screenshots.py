#!/usr/bin/env python3
"""Render the App Store screenshots for every locale.

The copy for each locale is `docs/appstore/strings/<locale>.json`; the layout
is `docs/appstore/slides.html`; the app screens behind it are
`docs/appstore/raw/<language>/`, falling back to the English captures for a
language that has none yet. Headless Chrome draws each slide at 1320×2868, the
6.9" size App Store Connect scales down for every smaller iPhone.

Usage:
    scripts/screenshots.py                 # every locale
    scripts/screenshots.py de-DE ja        # just these
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APPSTORE = ROOT / "docs" / "appstore"
STRINGS = APPSTORE / "strings"
OUT = ROOT / "fastlane" / "screenshots"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SLIDES = 5


def raw_language(locale: str) -> str:
    """The app screens to use: the locale's own language if captured."""
    for candidate in (locale, locale.split("-")[0]):
        if (APPSTORE / "raw" / candidate).is_dir():
            return candidate
    return "en"


def bundle(locales: list[str]) -> None:
    """slides.html is opened from disk, where fetch() is refused, so the copy
    goes in as a script."""
    table = {locale: json.loads((STRINGS / f"{locale}.json").read_text()) for locale in locales}
    (APPSTORE / "strings.js").write_text(
        "window.STRINGS = " + json.dumps(table, ensure_ascii=False) + ";\n"
    )


def render(locale: str, slide: int) -> Path:
    out = OUT / locale / f"{slide:02d}_iphone69.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    url = f"{(APPSTORE / 'slides.html').as_uri()}?l={locale}&n={slide}&raw={raw_language(locale)}"
    # Chrome instances sharing one profile directory refuse to run side by
    # side, and a headless run under load now and then exits without drawing.
    error = ""
    for _ in range(3):
        with tempfile.TemporaryDirectory() as profile:
            result = subprocess.run(
                [CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                 f"--user-data-dir={profile}", "--no-first-run",
                 "--force-device-scale-factor=1", "--window-size=1320,2868",
                 "--virtual-time-budget=10000", f"--screenshot={out}", url],
                capture_output=True, text=True, timeout=120,
            )
        if result.returncode == 0:
            return out
        error = result.stderr.strip()[-300:]
    raise RuntimeError(f"{locale} slide {slide}: {error}")


def main() -> int:
    every = sorted(path.stem for path in STRINGS.glob("*.json"))
    wanted = sys.argv[1:] or every
    unknown = sorted(set(wanted) - set(every))
    if unknown:
        print(f"no strings for: {', '.join(unknown)}", file=sys.stderr)
        return 1

    bundle(every)
    jobs = [(locale, slide) for locale in wanted for slide in range(1, SLIDES + 1)]
    with ThreadPoolExecutor(max_workers=6) as pool:
        for out in pool.map(lambda job: render(*job), jobs):
            print(out.relative_to(ROOT))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
