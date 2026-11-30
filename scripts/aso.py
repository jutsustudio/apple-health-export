#!/usr/bin/env python3
"""Check the App Store listing, and convert it to the form `asc` uploads.

The listing itself lives in fastlane/metadata as one plain file per field, so
that a change to the Polish subtitle reads as a change to the Polish subtitle.
This script does the two things that shape cannot do by itself: measure every
field against the App Store limits, and rewrite the tree into the JSON layout
`asc metadata push` expects.

Finding out that a subtitle is one character too long after the upload is a
slow way to find out.

Usage:
    scripts/aso.py --check
    scripts/aso.py --canonical DIR --version 1.1.0
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
METADATA = ROOT / "fastlane" / "metadata"

LIMITS = {
    "name": 30,
    "subtitle": 30,
    "keywords": 100,
    "promotional_text": 170,
    "description": 4000,
    "release_notes": 4000,
}
REQUIRED = ("name", "subtitle", "keywords", "promotional_text", "description")

# App Store Connect spells the same fields in camelCase, and keeps the first
# two on the app rather than on the version.
APP_INFO = {"name": "name", "subtitle": "subtitle"}
VERSION = {
    "description": "description",
    "keywords": "keywords",
    "promotional_text": "promotionalText",
    "release_notes": "whatsNew",
}


def read(locale: Path, field: str) -> str | None:
    path = locale / f"{field}.txt"
    return path.read_text().strip() if path.exists() else None


def fields(locale: Path) -> dict[str, str]:
    found = {name: read(locale, name) for name in LIMITS}
    return {name: text for name, text in found.items() if text}


def check(locale: str, texts: dict[str, str]) -> list[str]:
    problems = []
    for field in REQUIRED:
        if field not in texts:
            problems.append(f"{locale}: no {field}")

    for field, text in texts.items():
        if len(text) > LIMITS[field]:
            problems.append(f"{locale}/{field}: {len(text)} characters, limit {LIMITS[field]}")

    keywords = texts.get("keywords", "")
    if ", " in keywords or " ," in keywords:
        # A space next to a comma is a character spent on nothing. A space
        # inside a term is not: Vietnamese and Thai phrases need it.
        problems.append(f"{locale}/keywords: a space next to a comma")

    terms = [term.strip().lower() for term in keywords.split(",") if term.strip()]
    for term in sorted(set(term for term in terms if terms.count(term) > 1)):
        problems.append(f"{locale}/keywords: '{term}' twice")

    # The name and the subtitle are indexed too, so a keyword repeating one of
    # them buys nothing and costs the characters.
    titled = set(re.findall(r"\w+", f"{texts.get('name', '')} {texts.get('subtitle', '')}".lower()))
    for term in terms:
        if term in titled:
            problems.append(f"{locale}/keywords: '{term}' is already in the name or subtitle")

    return problems


def canonical(directory: Path, version: str, release_notes: bool) -> int:
    written = 0
    for locale in sorted(p for p in METADATA.iterdir() if p.is_dir()):
        texts = fields(locale)
        for subdirectory, mapping in (("app-info", APP_INFO), (f"version/{version}", VERSION)):
            payload = {
                key: texts[field]
                for field, key in mapping.items()
                if field in texts and (release_notes or field != "release_notes")
            }
            out = directory / subdirectory / f"{locale.name}.json"
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(json.dumps(payload, ensure_ascii=False))
            written += 1
    return written


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="measure against the limits")
    parser.add_argument("--canonical", type=Path, help="write the JSON tree asc pushes")
    parser.add_argument("--version", help="App Store version the listing belongs to")
    parser.add_argument("--release-notes", action="store_true", help="include what's new")
    args = parser.parse_args()

    locales = sorted(p for p in METADATA.iterdir() if p.is_dir())
    problems = [problem for locale in locales for problem in check(locale.name, fields(locale))]

    if problems:
        print("The listing is over the App Store limits:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1

    if args.canonical:
        if not args.version:
            parser.error("--canonical needs --version")
        written = canonical(args.canonical, args.version, args.release_notes)
        print(f"{written} files in {args.canonical}")
    elif args.check:
        widest = max(len(locale.name) for locale in locales)
        for locale in locales:
            texts = fields(locale)
            sizes = " ".join(f"{field[:4]} {len(texts.get(field, '')):>4}" for field in REQUIRED)
            print(f"{locale.name:<{widest}}  {sizes}")
        print(f"{len(locales)} locales, all within the limits")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
