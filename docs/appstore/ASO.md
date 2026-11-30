# App Store listing: how each market is written

The listing lives in `fastlane/metadata/<locale>/` (one file per field) and the
screenshot copy in `docs/appstore/strings/<locale>.json`. `en-US` is the
reference; every other locale is written for its own market, not translated
word for word.

## What the store indexes

- **Name (30)**, **subtitle (30)** and **keywords (100)** are searchable. The
  description is not (on iOS). The promotional text is not, but it is the first
  thing read under the screenshots.
- A word counts once. A keyword repeating a word already in the name or the
  subtitle is a wasted slot; `scripts/aso.py --check` flags it.
- Keywords are comma-separated, no spaces next to commas, singular forms, no
  duplicates, as close to 100 characters as possible. Multi-word phrases are
  split into words unless the language needs the phrase (Thai, Vietnamese).
- Some storefronts index more than one locale (US: en-US + es-MX; Canada:
  en-CA + fr-CA; Switzerland, Belgium and others mix too), so sibling locales
  should cover *different* terms rather than repeat each other's keywords.
- CJK, Thai and other scripts without spaces: characters are expensive per
  meaning, so pack the 100 characters with the shortest high-volume terms.

## The words people search with

What the app does, in the order people look for it: export / back up / save
Health data, steps, sleep, heart rate, HRV, workouts, ECG, as CSV / JSON /
Excel / spreadsheet, to a server (WebDAV, Nextcloud, NAS). Use each market's
own word for these: the Health app's localized name, the local word for
"backup", "export" and "spreadsheet", the local abbreviation for ECG (EKG in
German and Nordic languages, ЭКГ in Russian, 心電図 in Japanese).

Never in any field: "Apple", "iPhone", "Apple Watch" or another app's name
(review guideline 2.3.7). `healthkit` as a keyword is a technical term people
search for and has been accepted.

## Fields

| field | role |
|---|---|
| name | what it is, in the words people type: "Health data export & backup" |
| subtitle | the data that comes out and the files it lands in |
| keywords | everything else people search for, never a word from name/subtitle |
| promotional_text | the problem (the built-in export fails on large libraries) and the promise, ≤170 |
| description | the long form; ends with "Requires iOS 27." |

## Screenshots

`docs/appstore/strings/<locale>.json`, five slides. In a title, `\n` is the
line break and `*word*` is the one handwritten, underlined word. Titles stay
short (two lines of ~14 characters in Latin script) — long ones are shrunk to
fit and lose impact. Numbers use the local format (2,79 Mio., 1,3 Go).

Rendered by `scripts/screenshots.py` into `fastlane/screenshots/<locale>/`,
1320×2868 (6.9"). The app screens inside the phone come from
`docs/appstore/raw/<language>/` (`01-main`, `02-formats`, `03-data`,
`04-types`, `05-settings`, simulator captures with the status bar at 9:41);
a language without its own folder falls back to `raw/en`. Capture a
language's folder once the interface is translated, and re-run the script.
