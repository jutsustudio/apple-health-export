#!/usr/bin/env python3
"""Write the string catalog and the Info.plist strings for every language.

Each language is one file, `scripts/translations/<code>.json`, holding the
Info.plist strings and the interface strings keyed by their English text. A
count that needs grammatical agreement is an object of CLDR plural forms,
{"one": ..., "few": ..., "other": ...}, instead of a string.
`en.json` is the list of keys. A language is added by adding its file; the
catalog and `Resources/Localized/<code>.lproj` follow from it.

Usage:
    scripts/make_localizations.py           # write the catalog and lproj files
    scripts/make_localizations.py --check   # fail on any gap, write nothing
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
TABLES = Path(__file__).resolve().parent / "translations"
LOCALIZED = RESOURCES / "Localized"

# Whatever SwiftUI takes a literal from and shows to a person.
SHOWN = re.compile(
    r'(?:StatBlock\(label:\s*|(?:Text|Label|GlowLabel|Toggle|Button|Picker|LabeledContent|ContentUnavailableView'
    r'|TextField|SecureField|navigationTitle|confirmationDialog|alert)\(\s*)"([^"\\]{3,})"'
)
# %@, %lld, %1$@ and the like must survive translation unchanged.
PLACEHOLDER = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f)")


def load() -> tuple[dict, dict[str, dict]]:
    source = json.loads((TABLES / "en.json").read_text())
    languages = {
        path.stem: json.loads(path.read_text())
        for path in sorted(TABLES.glob("*.json"))
        if path.stem != "en"
    }
    return source, languages


def gaps(source: dict, languages: dict[str, dict]) -> list[str]:
    problems = []
    for path in sorted((ROOT / "Sources" / "App").glob("*.swift")):
        for match in SHOWN.finditer(path.read_text()):
            if match.group(1) not in source["UI"]:
                problems.append(f"{path.name}: not in en.json: {match.group(1)[:70]}")
    for code, table in languages.items():
        for key in source["InfoPlist"]:
            if not table.get("InfoPlist", {}).get(key):
                problems.append(f"{code}: InfoPlist {key} missing")
        for key in source["UI"]:
            value = table.get("UI", {}).get(key)
            forms = value.values() if isinstance(value, dict) else [value]
            if not value or not all(forms) or (isinstance(value, dict) and "other" not in value):
                problems.append(f"{code}: missing: {key[:70]}")
                continue
            wanted = sorted(PLACEHOLDER.findall(key))
            for form in forms:
                found = sorted(re.sub(r"%\d+\$", "%", p) for p in PLACEHOLDER.findall(form))
                if found != wanted:
                    problems.append(f"{code}: placeholders differ: {key[:50]} -> {form[:50]}")
        for key in table.get("UI", {}):
            if key not in source["UI"]:
                problems.append(f"{code}: stale key: {key[:70]}")
    return problems


def unit(value: str | dict) -> dict:
    if isinstance(value, dict):
        return {"variations": {"plural": {
            form: {"stringUnit": {"state": "translated", "value": text}} for form, text in value.items()
        }}}
    return {"stringUnit": {"state": "translated", "value": value}}


def write_catalog(source: dict, languages: dict[str, dict]) -> Path:
    catalog = {"sourceLanguage": "en", "version": "1.0", "strings": {}}
    for key, english in source["UI"].items():
        tables = {"en": english, **{code: table["UI"].get(key) for code, table in languages.items()}}
        localizations = {
            code: unit(value)
            for code, value in tables.items()
            if value and (code != "en" or isinstance(value, dict))
        }
        catalog["strings"][key] = {"extractionState": "manual", "localizations": localizations}
    path = RESOURCES / "Localizable.xcstrings"
    path.write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    return path


def write_info_plist_strings(source: dict, languages: dict[str, dict]) -> int:
    tables = {"en": source, **languages}
    for code, table in tables.items():
        directory = LOCALIZED / f"{code}.lproj"
        directory.mkdir(parents=True, exist_ok=True)
        values = table["InfoPlist"]
        lines = [f'"{key}" = {json.dumps(value, ensure_ascii=False)};' for key, value in sorted(values.items())]
        (directory / "InfoPlist.strings").write_text("\n".join(lines) + "\n")
    return len(tables)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="fail on any missing or broken translation")
    source, languages = load()

    if parser.parse_args().check:
        problems = gaps(source, languages)
        for problem in problems:
            print(problem, file=sys.stderr)
        if problems:
            print(f"{len(problems)} localization problem(s)", file=sys.stderr)
            return 1
        return 0

    catalog = write_catalog(source, languages)
    plists = write_info_plist_strings(source, languages)
    print(f"{catalog.relative_to(ROOT)}: {len(source['UI'])} keys x {len(languages)} languages")
    print(f"{plists} InfoPlist.strings")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
