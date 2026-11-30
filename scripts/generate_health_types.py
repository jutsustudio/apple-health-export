#!/usr/bin/env python3
"""Generate the HealthKit catalog from the SDK headers.

HealthKit publishes no runtime list of its own sample types. The identifiers
are string constants rather than an enum, so nothing conforms to CaseIterable
and every exporter ends up carrying a hand-copied list that silently ages.

The headers are machine-readable, and they carry three things the API never
exposes at runtime: the canonical unit of each quantity type, the value enum
of each category type, and the constant names behind every raw integer. Apple's
own export writes those names rather than the numbers, and a bare 4 in a sleep
record means nothing to anyone downstream.

Usage:
    scripts/generate_health_types.py [--check]

--check exits non-zero when the committed file is out of date rather than
rewriting it, which is what the quality gate runs.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "Sources" / "Generated" / "HealthTypes.swift"

# HK_EXTERN HKQuantityTypeIdentifier const HKQuantityTypeIdentifierStepCount
#     API_AVAILABLE(ios(8.0), ...);   // count, Cumulative
DECL = re.compile(
    r"^HK_EXTERN\s+HK(?P<kind>Quantity|Category|Characteristic|Correlation)TypeIdentifier"
    r"\s+const\s+HK(?P=kind)TypeIdentifier(?P<name>\w+)\s*"
    r"(?P<attrs>[^;]*);"
    r"(?:\s*//\s*(?P<note>.*?))?\s*$"
)
SECTION = re.compile(r"^//\s*(?P<title>[A-Z][A-Za-z ]+)\s*$")
IOS_AVAILABILITY = re.compile(r"\bios\((?P<version>\d+(?:\.\d+)?)\)")

# typedef NS_ENUM(NSInteger, HKCategoryValueSleepAnalysis) {
ENUM_OPEN = re.compile(r"^typedef NS_ENUM\(NS\w+,\s*(?P<name>\w+)\)")
#     HKCategoryValueSleepAnalysisAsleepDeep API_AVAILABLE(...) = 4,
#     HKWorkoutActivityTypeArchery,            <- NS_ENUM keeps counting
ENUM_CASE = re.compile(r"^\s+(?P<name>HK\w+)\s*(?:=\s*(?P<value>[^,]+?))?\s*,")


def strip_attribute(line: str) -> tuple[str, str]:
    """Cut an API_… attribute out of a line, parentheses balanced.

    Availability macros nest their own parens and carry commas, which is enough
    to defeat any single regex.
    """
    start = line.find("API_")
    if start == -1:
        return line, ""
    try:
        open_paren = line.index("(", start)
    except ValueError:
        return line, ""
    depth = 0
    for index in range(open_paren, len(line)):
        if line[index] == "(":
            depth += 1
        elif line[index] == ")":
            depth -= 1
            if depth == 0:
                return line[:start] + line[index + 1:], line[start:index + 1]
    return line[:start], line[start:]

# Enums whose names the export writes out. Category values cover the sample
# types; the rest turn workouts, ECGs and the "Me" record into words.
EXTRA_ENUMS = {
    # Its own header from iOS 27; inside HKWorkout.h before that.
    "HKWorkoutActivityType.h": ["HKWorkoutActivityType"],
    "HKWorkout.h": ["HKWorkoutActivityType"],
    "HKElectrocardiogram.h": ["HKElectrocardiogramClassification", "HKElectrocardiogramSymptomsStatus"],
    "HKCharacteristicValues.h": [
        "HKBiologicalSex", "HKBloodType", "HKFitzpatrickSkinType",
        "HKWheelchairUse", "HKActivityMoveMode",
    ],
}


def sdk_headers() -> Path:
    sdk = subprocess.run(
        ["xcrun", "--sdk", "iphoneos", "--show-sdk-path"],
        capture_output=True, text=True, check=True,
    ).stdout.strip()
    root = Path(sdk) / "System/Library/Frameworks/HealthKit.framework/Headers"
    if not (root / "HKTypeIdentifiers.h").exists():
        sys.exit(f"HealthKit headers not found under {sdk}")
    return root


def parse_identifiers(header: Path) -> dict[str, list[dict]]:
    out: dict[str, list[dict]] = {k: [] for k in ("Quantity", "Category", "Characteristic", "Correlation")}
    section = ""
    for line in header.read_text().splitlines():
        heading = SECTION.match(line)
        if heading:
            section = heading.group("title").strip()
            continue
        decl = DECL.match(line)
        if not decl:
            continue
        attrs = decl.group("attrs")
        # A deprecated identifier still resolves, but referencing it makes the
        # build noisy for a type Health itself no longer writes.
        if "API_DEPRECATED" in attrs or "API_UNAVAILABLE(ios" in attrs:
            continue
        available = IOS_AVAILABILITY.search(attrs)
        if not available:
            continue  # watchOS-only, nothing to read on this platform
        out[decl.group("kind")].append({
            "name": decl.group("name"),
            "group": section,
            "note": (decl.group("note") or "").strip(),
        })
    return out


def parse_enums(header: Path, wanted: list[str] | None = None) -> dict[str, dict[int, str]]:
    """Read NS_ENUM blocks as {enum name: {raw value: constant name without its prefix}}."""
    out: dict[str, dict[int, str]] = {}
    by_name: dict[str, int] = {}
    current = ""
    next_value = 0
    for raw_line in header.read_text().splitlines():
        opened = ENUM_OPEN.match(raw_line)
        if opened:
            name = opened.group("name")
            current = name if wanted is None or name in wanted else ""
            next_value = 0
            by_name = {}
            if current:
                out.setdefault(current, {})
            continue
        if not current:
            continue
        if raw_line.startswith("}"):
            current = ""
            continue
        line, attribute = strip_attribute(raw_line)
        case = ENUM_CASE.match(line.split("//")[0])
        if not case:
            continue
        written = case.group("value")
        if written is None:
            value = next_value
        elif re.fullmatch(r"-?\d+", written.strip()):
            value = int(written.strip())
        else:
            # An alias of an earlier constant, which is how deprecated names
            # keep working. Resolve it so the counter stays in step.
            value = by_name.get(written.strip())
            if value is None:
                continue
        next_value = value + 1
        by_name[case.group("name")] = value
        if "API_DEPRECATED" in attribute:
            continue
        label = case.group("name")
        if label.startswith(current) and label != current:
            label = label[len(current):]
        # First definition wins: later ones are aliases of the same number.
        out[current].setdefault(value, label)
    return {name: values for name, values in out.items() if values}


# Where the header's canonical unit is correct and useless. Apple documents
# heart rate as count/s, so a pulse of 74 exports as 1.2333 and every consumer
# has to know to multiply. Both of these are read in a different HKUnit, which
# is as faithful as the original — the same measurement, a sane scale.
UNIT_OVERRIDES = {
    "HeartRate": "count/min",
    "RespiratoryRate": "count/min",
}


def split_quantity_note(note: str) -> tuple[str, str]:
    """"count, Cumulative" -> ("count", "cumulative").

    UVExposure is the one identifier with an empty unit; it is a dimensionless
    index, which HealthKit stores as a plain count.
    """
    unit, _, style = note.partition(",")
    unit = unit.strip() or "count"
    return unit, "cumulative" if "Cumulative" in style else "discrete"


def swift_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


PREAMBLE = '''// Generated by scripts/generate_health_types.py — do not edit.
// Source: {sdk}, HealthKit headers.

import HealthKit

/// Every sample type the installed SDK knows about, with the unit its header
/// documents. Identifiers are built from their raw string: a HealthKit
/// identifier constant is equal to its own name, which is also what Apple's
/// `export.xml` writes in `type=`.
enum HealthTypeCatalog {{
    static let sdk = {sdkLiteral}

    enum Aggregation: String, Sendable {{
        case cumulative
        case discrete
    }}

    struct QuantityType: Sendable, Hashable {{
        let name: String
        let group: String
        let unit: String
        let aggregation: Aggregation

        var rawIdentifier: String {{ "HKQuantityTypeIdentifier" + name }}
        var identifier: HKQuantityTypeIdentifier {{ HKQuantityTypeIdentifier(rawValue: rawIdentifier) }}
        var type: HKQuantityType? {{ HKObjectType.quantityType(forIdentifier: identifier) }}
    }}

    struct CategoryType: Sendable, Hashable {{
        let name: String
        let group: String
        /// The `HKCategoryValue…` enum the header names, when the raw integer
        /// means something beyond "it happened".
        let valueEnum: String?

        var rawIdentifier: String {{ "HKCategoryTypeIdentifier" + name }}
        var identifier: HKCategoryTypeIdentifier {{ HKCategoryTypeIdentifier(rawValue: rawIdentifier) }}
        var type: HKCategoryType? {{ HKObjectType.categoryType(forIdentifier: identifier) }}
    }}

    struct SimpleType: Sendable, Hashable {{
        let name: String
        let group: String
    }}

    /// Constant names by enum, so raw integers can be written as words.
    /// Keyed by the enum name; values have the enum's own prefix stripped.
    static let enumLabels: [String: [Int: String]] = [
{enums}    ]

    static func label(_ value: Int, in enumName: String?) -> String? {{
        guard let enumName else {{ return nil }}
        return enumLabels[enumName]?[value]
    }}

'''


def render(types, enums, sdk_name: str) -> str:
    enum_lines = []
    for name in sorted(enums):
        pairs = ", ".join(f"{raw}: {swift_string(label)}" for raw, label in sorted(enums[name].items()))
        enum_lines.append(f"        {swift_string(name)}: [{pairs}],\n")

    lines = [PREAMBLE.format(sdk=sdk_name, sdkLiteral=swift_string(sdk_name), enums="".join(enum_lines))]

    body = ["    static let quantities: [QuantityType] = ["]
    for entry in types["Quantity"]:
        unit, aggregation = split_quantity_note(entry["note"])
        unit = UNIT_OVERRIDES.get(entry["name"], unit)
        body.append(
            f"        QuantityType(name: {swift_string(entry['name'])}, "
            f"group: {swift_string(entry['group'])}, "
            f"unit: {swift_string(unit)}, aggregation: .{aggregation}),"
        )
    body += ["    ]", "", "    static let categories: [CategoryType] = ["]
    for entry in types["Category"]:
        note = entry["note"]
        value_enum = swift_string(note) if note.startswith("HKCategoryValue") else "nil"
        body.append(
            f"        CategoryType(name: {swift_string(entry['name'])}, "
            f"group: {swift_string(entry['group'])}, valueEnum: {value_enum}),"
        )
    body.append("    ]")

    for kind, prop in (("Characteristic", "characteristics"), ("Correlation", "correlations")):
        body += ["", f"    static let {prop}: [SimpleType] = ["]
        for entry in types[kind]:
            body.append(
                f"        SimpleType(name: {swift_string(entry['name'])}, "
                f"group: {swift_string(entry['group'])}),"
            )
        body.append("    ]")

    body += ["}", ""]
    lines.append("\n".join(body))
    return "".join(lines)


def build(headers: Path) -> tuple[dict, dict, str]:
    types = parse_identifiers(headers / "HKTypeIdentifiers.h")
    enums = parse_enums(headers / "HKCategoryValues.h")
    for filename, wanted in EXTRA_ENUMS.items():
        if (headers / filename).exists():
            enums.update(parse_enums(headers / filename, wanted))
    missing = {name for names in EXTRA_ENUMS.values() for name in names} - enums.keys()
    if missing:
        raise SystemExit(f"enums not found in any header: {sorted(missing)}")
    return types, enums, headers.parents[4].name


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if the committed file is stale")
    args = parser.parse_args()

    types, enums, sdk_name = build(sdk_headers())
    rendered = render(types, enums, sdk_name)

    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text() != rendered:
            print(f"{OUTPUT.relative_to(ROOT)} is stale — run scripts/generate_health_types.py", file=sys.stderr)
            return 1
        return 0

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(rendered)
    counts = {kind: len(entries) for kind, entries in types.items()}
    print(f"{OUTPUT.relative_to(ROOT)}: {counts}, {len(enums)} enums, from {sdk_name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
