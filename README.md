<p align="center">
  <img src="docs/hero.png" alt="Health Export: export Apple Health data from iPhone to CSV, JSON, XML and SQLite" width="100%">
</p>

<p align="center">
  <a href="https://github.com/jutsustudio/apple-health-export/actions/workflows/ci.yml"><img src="https://github.com/jutsustudio/apple-health-export/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/iOS-27%2B-000000.svg" alt="iOS 27+">
  <img src="https://img.shields.io/badge/Swift-6.0-F05138.svg" alt="Swift 6">
  <a href="https://apps.apple.com/app/id6808153529"><img src="https://img.shields.io/badge/App%20Store-free-0D96F6.svg" alt="Free on the App Store"></a>
</p>

# Health Export: export Apple Health data to CSV, JSON, XML and SQLite

**Health Export** is a free, open-source iPhone app that exports your entire
Apple Health (HealthKit) history to CSV, NDJSON, Apple's XML format and SQLite,
including on large libraries where the Health app's own "Export All Health
Data" fails. Every sample type, every year, streamed straight to files on the
phone, with incremental exports and optional upload to a WebDAV server such as
Nextcloud. No account, no analytics, no cloud of ours.

<p align="center">
  <a href="https://apps.apple.com/app/id6808153529"><b>Download on the App Store</b></a> ·
  <a href="https://getnexis.app/health-export/">Website</a> ·
  <a href="#building-from-source">Build from source</a> ·
  <a href="#faq">FAQ</a>
</p>

<p align="center">
  <img src="docs/screenshots/01.jpg" width="19%" alt="Health Export main screen with 191 Apple Health data types ready to export">
  <img src="docs/screenshots/02.jpg" width="19%" alt="Choosing export formats: NDJSON, CSV, Apple XML and SQLite">
  <img src="docs/screenshots/03.jpg" width="19%" alt="Exported Apple Health data: steps, heart rate, sleep and workouts">
  <img src="docs/screenshots/04.jpg" width="19%" alt="Picking which HealthKit sample types to export">
  <img src="docs/screenshots/05.jpg" width="19%" alt="Settings: WebDAV and Nextcloud upload, background export">
</p>

## Why the built-in Apple Health export fails

The Health app can export everything it knows about you. It builds one XML
document in a single pass, and on a library of any size the process is killed
before it finishes. The export that started this project stops at exactly
883,949,568 bytes — 843.0 MiB, aligned to 64 KiB, cut mid-element. Everything
the document keeps at the end went with it: sleep, workouts, heart rate
variability, the activity rings.

Health Export reads the same store in bounded pages and writes each one to disk
before asking for the next. Memory does not grow with the size of the library.
The first real run off a phone wrote 1.3 GB — 2.79 million samples across five
and a half years — without noticing.

## Features

- **Every data type HealthKit has.** The catalog is generated from the SDK
  headers, so it does not go stale: 191 sample types on iOS 27.
- **Four formats in one pass:** CSV, NDJSON (JSON Lines), Apple's `export.xml`
  layout and a SQLite database of daily totals.
- **Incremental exports.** The next export contains only what changed since the
  last one, deletions included.
- **Scope by type and date.** Pick types, see which ones are empty, stop at a date.
- **Send it anywhere.** Files, AirDrop and the share sheet, or a WebDAV folder
  such as Nextcloud, optionally on a daily background schedule.
- **Private by design.** Nothing leaves the phone unless you send it. No
  account, no analytics, no server of ours.
- Localized into 33 languages.

## What data it exports

Everything the Health app stores and HealthKit lets an app read, including:

- **Activity:** steps, distance, flights climbed, active and resting energy,
  exercise and stand minutes, activity rings
- **Heart:** heart rate, resting and walking heart rate, heart rate variability
  (HRV), ECG recordings with their voltage traces
- **Sleep:** sleep stages, with overlapping records merged
- **Workouts:** type, duration, energy, distance and GPS routes
- **Body and vitals:** weight, body fat, blood pressure, blood oxygen,
  respiratory rate, body temperature
- **Nutrition, cycle tracking, mindfulness, hearing, mobility** and the rest of
  the catalog

## Health Export vs. the Health app's built-in export

| | Health app export | Health Export |
|---|---|---|
| Large libraries (1 GB+) | Killed before it finishes | Streams in pages, finishes |
| Formats | One XML file in a zip | CSV, NDJSON, XML, SQLite |
| Incremental | Always the whole store | Only what changed |
| Choose types and dates | No | Yes |
| Automatic upload | No | WebDAV / Nextcloud, daily |
| Source code | Closed | MIT, this repository |

## What it writes

| | |
|---|---|
| **NDJSON** | One file per type, one sample per line. Any line reads without the ones around it, so a partial export is still a usable one. |
| **CSV** | One file per type, plus ECG traces and GPS routes in their own files. |
| **XML** | The element and attribute names Apple's `export.xml` uses, for tools already written against it. |
| **SQLite** | Daily totals in the [`healthkit-rs`](https://github.com/jutsustudio/healthkit-rs) schema. |

All four are written in a single pass over the data.

## How it works

**It streams.** Every read is one anchored page — `HKAnchoredObjectQueryDescriptor`
with a `limit` — written and released before the next is requested.

**It resumes.** HealthKit answers "what changed since this anchor". The anchors
are kept, so a second export costs only what arrived since the first, and
carries deletions — which the XML format cannot express at all.

**It knows every type.** `HKQuantityTypeIdentifier` is a string constant, not an
enum: nothing conforms to `CaseIterable`, and every exporter ends up with a
hand-copied list that silently ages. `scripts/generate_health_types.py` reads
the identifiers out of the installed SDK's headers instead, along with two
things the API never exposes at runtime — the canonical unit of each quantity
type and the constant name behind each raw integer. Point it at a newer Xcode
and the catalog grows on its own.

The header is not the last word. iOS 26.2 declares
`HKCategoryTypeIdentifierEnvironmentalAudioExposureEvent` as available and then
has no such category type, so the catalog is filtered against the store before
anything reaches a query.

**It keeps what belongs together.** Blood pressure is two ordinary quantity
samples; only the correlation records that one cuff produced both. Correlations
are read first so the XML can nest their members and skip writing them twice.

## The daily tables

The SQLite output carries two corrections learned from real exports. A
cumulative metric written by several sources is not summed across them — the
phone and the watch counted the same steps, so the fullest source wins. And
sleep records overlap heavily: one night arrives as dozens of records, some
byte-identical, so the intervals are merged before they are measured.

## Units

Every quantity is read in the unit its SDK header documents, and that unit
travels with the value. Two are overridden because the canonical one is correct
and useless: heart rate and respiratory rate are documented as `count/s`, so a
pulse of 74 would export as 1.2333.

Percentages need reading carefully. HealthKit's `%` is a fraction: blood oxygen
at 97% comes out as `0.97`, with `%` recorded beside it. That is HealthKit's own
convention, the value and the unit agree, and the export does not quietly
rescale it.

## What it does not do

Clinical records — the documents a hospital shares into Health — need the
`com.apple.developer.healthkit.access` entitlement, which Apple grants on
request rather than on demand.

Correlation types cannot be named in an authorization request at all; HealthKit
refuses by raising an Objective-C exception that no Swift `catch` can reach.
Their members carry the authorization instead.

## FAQ

### How do I export all my Apple Health data from iPhone?

Install Health Export, allow it to read Health, and tap **Export**. It writes
every type you allowed to files on the phone, which you can save to Files,
AirDrop to a Mac or upload to a WebDAV server.

### How do I export Apple Health data to CSV or Excel?

Choose CSV in the formats screen. You get one CSV file per data type, plus ECG
traces and GPS routes in their own files, ready for Excel, Numbers, Google
Sheets, pandas or R.

### Why does "Export All Health Data" fail or never finish?

The Health app writes the whole library as one XML document in memory, and
iOS kills the process on large libraries. Health Export writes in bounded pages
instead, so the size of the library does not matter.

### Can I keep using tools written for Apple's export.xml?

Yes. The XML format uses the same element and attribute names as Apple's
`export.xml`.

### Does my health data leave the phone?

Only where you send it. There is no account and no analytics, and the app talks
to no server except the WebDAV folder you configure.

### Is it free?

Yes. Free on the App Store, and the source is MIT-licensed.

## Where an export goes

Files, the share sheet, or a `PUT` to a WebDAV folder — Nextcloud, or anything
else that speaks it. The password lives in the keychain; nothing else leaves
the phone. A background processing task keeps the anchors moving while the app
is closed, so the export waiting for you is never the whole store again.

## Building from source

Requirements:

- Xcode 27 or later (iOS 27 SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and
  [SwiftLint](https://github.com/realm/SwiftLint): `brew install xcodegen swiftlint`
- An Apple developer account, for running on a device

```console
$ git clone https://github.com/jutsustudio/apple-health-export.git
$ cd apple-health-export
$ cp Config.example.xcconfig Config.xcconfig   # your team and bundle identifier
$ xcodegen generate
$ open HealthExport.xcodeproj                  # and press Run
```

Nothing else in the tree names an identity: the background task identifier and
the keychain service are derived from whatever bundle the app was built as.

Two things have to exist on the developer account before a device build will
sign: a bundle identifier registered with the HealthKit capability, and a
provisioning profile for it. Without the capability the wildcard team profile
carries no HealthKit entitlement and the build is refused.

The simulator has no Health data, so a simulator run proves the parsing and
nothing about the reading. The first run on a phone is the real test.

## Project layout

```
Sources/
  App/         screens and app state
  Export/      HealthKit reading, the four writers, background export
  Upload/      WebDAV and keychain
  Design/      shared styling
  Generated/   HealthTypes.swift, generated from the SDK headers
Tests/         unit tests and UI tests
Resources/     icon, Info.plist, entitlements, string catalog
scripts/       code generation, quality gate, release and App Store tooling
fastlane/      the App Store listing, one folder per locale
docs/          README images and the screenshot template
```

## Development

[`CONTRIBUTING.md`](CONTRIBUTING.md) covers the layout, the generated files and
what the quality gate checks. In short:

```console
$ scripts/quality_gate.sh
$ xcodebuild -project HealthExport.xcodeproj -scheme HealthExport \
      -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

`scripts/preflight.py` reads a built bundle for the things App Store delivery
rejects — an iPad device family without the four orientations it requires, an
entitlement without the purpose string that has to explain it, a missing
encryption declaration, a background identifier registered in code but not in
Info.plist. Cheaper than finding out by email an hour after an upload.

## Contributing

Issues and pull requests are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md)
first; the quality gate and the tests have to pass. For a security problem,
follow [`SECURITY.md`](SECURITY.md) rather than opening a public issue.

## Related

- [`healthkit-rs`](https://github.com/jutsustudio/healthkit-rs): a Rust CLI
  that converts the Health app's own `export.zip` into SQLite. Health Export's
  SQLite output uses the same schema, so queries written for one work on the
  other.

## Licence

MIT. See [LICENSE](LICENSE).

Health Export is not affiliated with Apple. Apple Health and HealthKit are
trademarks of Apple Inc.
