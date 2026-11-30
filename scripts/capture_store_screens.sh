#!/usr/bin/env bash
# Capture the app screens the App Store screenshots are built around, in every
# interface language, into docs/appstore/raw/<language>/. Then run
# scripts/screenshots.py to put them into the store frames.
#
#   SIMULATOR        UDID or name of a booted iPhone simulator (6.9" or 6.3")
#   STORE_LANGUAGES  optional comma list of folders to redo, e.g. "de,ru"
#   DERIVED_DATA     optional build folder
#
# The Settings screen is captured from here with `simctl io`, because a UI
# test's own screenshot leaves the password field blank.

set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

SIMULATOR="${SIMULATOR:?set SIMULATOR to a booted simulator}"
OUT="${ROOT_DIR}/docs/appstore/raw"
mkdir -p "${OUT}"

xcrun simctl status_bar "${SIMULATOR}" override --time 9:41 \
  --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState discharging --batteryLevel 100

# Answer the test's capture requests until it finishes.
(
  while true; do
    find "${OUT}" -name '*.request' | while read -r request; do
      xcrun simctl io "${SIMULATOR}" screenshot "${request%.request}.png" >/dev/null 2>&1
      rm -f "${request}"
    done
    sleep 0.3
  done
) &
WATCHER=$!
trap 'kill ${WATCHER} 2>/dev/null' EXIT

build=(-project HealthExport.xcodeproj -scheme HealthExport -destination "id=${SIMULATOR}")
[[ -n "${DERIVED_DATA:-}" ]] && build+=(-derivedDataPath "${DERIVED_DATA}")

TEST_RUNNER_STORE_SCREENSHOTS="${OUT}" \
TEST_RUNNER_STORE_LANGUAGES="${STORE_LANGUAGES:-}" \
  xcodebuild test "${build[@]}" \
  -only-testing:HealthExportUITests/StoreScreenshotsUITests
