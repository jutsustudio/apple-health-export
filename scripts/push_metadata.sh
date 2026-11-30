#!/usr/bin/env bash
# Publish the listing in fastlane/metadata to App Store Connect.
#
# Not `asc migrate import`: it insists on a screenshot in every locale
# directory and refuses to run without them, which would make the text
# unpublishable until the pictures exist.
#
#   ASC_PROFILE      credentials to use, from `asc auth status`
#   ASC_APP_ID       from `asc apps list`
#   ASC_VERSION      the App Store version string, e.g. 1.1.0
#   ASC_WHATS_NEW=1  include release notes; App Store Connect refuses them
#                    until a build is attached to the version
#   ASC_DRY_RUN=1    print the changes instead of making them

set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

PROFILE="${ASC_PROFILE:?set ASC_PROFILE}"
APP_ID="${ASC_APP_ID:?set ASC_APP_ID}"
VERSION="${ASC_VERSION:?set ASC_VERSION}"

CANONICAL=$(mktemp -d)
trap 'rm -rf "${CANONICAL}"' EXIT

args=(--canonical "${CANONICAL}" --version "${VERSION}")
[[ "${ASC_WHATS_NEW:-0}" == "1" ]] && args+=(--release-notes)
python3 scripts/aso.py "${args[@]}"

push=(--app "${APP_ID}" --version "${VERSION}" --dir "${CANONICAL}" --output table)
[[ "${ASC_DRY_RUN:-0}" == "1" ]] && push+=(--dry-run)
asc --profile "${PROFILE}" metadata push "${push[@]}"
