#!/usr/bin/env bash
# Everything that has to hold before a commit. Cheap enough to run every time.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

echo "[quality] catalog is in step with the installed SDK"
python3 scripts/generate_health_types.py --check

echo "[quality] every string the interface shows has a translation"
python3 scripts/make_localizations.py --check

echo "[quality] the store listing is inside the App Store limits"
python3 scripts/aso.py --check > /dev/null

if command -v swiftlint >/dev/null 2>&1; then
  echo "[quality] swiftlint"
  swiftlint lint --config .swiftlint.yml --quiet
else
  echo "[quality] swiftlint not installed, skipping"
fi

MAX_SWIFT_FILE_LINES=1500
violations=0
while read -r lines path; do
  [[ "${path}" == "total" ]] && continue
  if (( lines > MAX_SWIFT_FILE_LINES )); then
    echo "[quality] ERROR: ${path} has ${lines} lines (limit ${MAX_SWIFT_FILE_LINES})"
    violations=1
  fi
done < <(find Sources Tests -type f -name '*.swift' -exec wc -l {} +)
(( violations == 0 )) || exit 1

echo "[quality] passed"
