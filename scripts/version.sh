#!/usr/bin/env bash
# The two numbers a build carries, from one place each.
#
#   marketing  CFBundleShortVersionString — what a person sees, set by hand in
#              project.yml when a release is worth naming.
#   build      CFBundleVersion — the number of commits plus BUILD_OFFSET.
#              Monotonic by construction, and it points at exactly one
#              revision.
#
# BUILD_OFFSET is the number of commits squashed away when the history was
# collapsed for publishing. Builds up to 67 were uploaded before that, and App
# Store Connect refuses a build number it has already seen.
#
# App Store Connect requires the build number to rise within a marketing
# version, so a version train started with timestamps cannot be continued with
# a counter: bump the marketing version when changing the scheme.
#
# Usage:
#   scripts/version.sh            # 1.1.0 (52)
#   scripts/version.sh --build    # 52
#   scripts/version.sh --marketing

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

marketing() { sed -n 's/^ *MARKETING_VERSION: *"*\([0-9.]*\)"*/\1/p' project.yml | head -1; }
BUILD_OFFSET=67
build() { echo $(( $(git rev-list --count HEAD) + BUILD_OFFSET )); }

case "${1:-}" in
  --build)     build ;;
  --marketing) marketing ;;
  *)           echo "$(marketing) ($(build))" ;;
esac
