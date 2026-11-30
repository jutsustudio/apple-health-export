# Contributing

## Getting it to build

```console
$ cp Config.example.xcconfig Config.xcconfig   # your team and bundle identifier
$ xcodegen generate
$ scripts/quality_gate.sh
```

The Xcode project is generated from `project.yml` and is not tracked.
`Sources/Generated/HealthTypes.swift` is generated too, but committed:
`scripts/generate_health_types.py` reads the identifiers, units and value enums
out of the installed SDK's headers, and the file names the SDK it came from.
Regenerate it against the Xcode version CI uses, or the gate fails there.
Change the catalog by changing the generator, never the output — the gate fails
when the two disagree.

## Before opening a pull request

```console
$ scripts/quality_gate.sh
$ xcodebuild -project HealthExport.xcodeproj -scheme HealthExport \
      -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

The gate checks that the catalog matches the installed SDK, that SwiftLint is
happy, and that no source file has grown past 1500 lines.

CI runs the same checks except the catalog, and no build or tests: the hosted
macOS images do not carry Xcode 27 yet. Run both commands above before opening a
pull request.

## The icon

`Resources/AppIcon.icon` is an Icon Composer document. The background is a
gradient declared in its `icon.json`; the four foreground layers (three fanned
file cards and the pulse) are flat PNGs rendered from the SVGs in
`Resources/IconSource`. The system adds the Liquid Glass highlights, shadows and
translucency, and derives the dark, clear and tinted appearances, so the
artwork carries no effects of its own. To change a layer, edit its SVG and run:

```console
$ for n in 1-violet 2-cyan 3-mint 4-pulse; do rsvg-convert -w 1024 -h 1024 Resources/IconSource/$n.svg -o Resources/AppIcon.icon/Assets/$n.png; done
```

Or open the document in Icon Composer to tune the glass per layer.

## What the tests are for

Unit tests cover the parts that are wrong quietly: the aggregation rules, the
writers' escaping, the unit each quantity is read in. Two of them exist because
a real export came back wrong — a cumulative metric summed across sources, a
night of sleep counted dozens of times.

UI tests cover what unit tests cannot see. A row that does not respond to a tap
looks fine in a model test; it shipped once.

`scripts/preflight.py` reads a built bundle for the things App Store delivery
rejects. Two of its checks exist because a build came back rejected for exactly
those reasons.

## Versions

Two numbers, one source each.

`MARKETING_VERSION` in `project.yml` is what a person sees, and it is set by
hand when a release is worth naming. `CURRENT_PROJECT_VERSION` is the number of
commits, plus a fixed offset for the history squashed before publishing,
taken at archive time:

```console
$ scripts/version.sh                    # 1.1.0 (68)
$ xcodebuild archive … CURRENT_PROJECT_VERSION=$(scripts/version.sh --build)
```

Counting commits gives a build number that only ever rises and points at
exactly one revision, which a timestamp does neither of usefully.

App Store Connect requires the build number to increase within a marketing
version, so a train started under one scheme cannot be continued under another
with smaller numbers — the first builds went out as timestamps, and 1.1.0 is
where the counter starts.

## Style

Comments explain why, not what. If a line needs a comment to say what it does,
the line is the problem. Anything surprising — an override, a threshold, a
workaround — carries the observation that forced it, because the next person to
read it will otherwise remove it.

English only, everywhere: code, comments, configuration, commit messages.
