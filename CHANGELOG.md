# Changelog

## 1.1.0

Everything below shipped to TestFlight under version 1.0 as it was written;
1.1.0 is where the build number becomes a count of commits rather than a
timestamp.

- Exports already on the phone can be listed and deleted, one at a time or all
  at once, and a setting keeps only the newest few.
- An incremental export can be sent to a WebDAV folder on its own, about once a
  day, and is removed from the phone once it has arrived. The background task
  had never actually run: it was registered and never scheduled.
- The scope can stop at a date instead of always reading the whole library.
- Sending reports how far along it is; packing runs off the main actor, where
  it used to freeze the interface with nothing on screen to say why.
- The type picker can ask each type for a single sample and mark the empty
  ones, which is most of a stock library.
- Heart rate and respiratory rate are read per minute. Apple documents them as
  `count/s`, so a pulse of 74 was exporting as 1.2333.
- The database no longer ships a journal beside it.
- Correlation types are out of the authorization request. HealthKit refuses
  them by raising an Objective-C exception, and the app died on the first tap
  of Export.
- The screens are system lists rather than hand-drawn cards.

## 1.0

First builds. Streaming export in NDJSON, CSV, Apple's XML layout and SQLite,
from a type catalog generated out of the SDK headers.
