#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FALLBACK_REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
if [ -n "${CI_PRIMARY_REPOSITORY_PATH:-}" ] && [ -f "${CI_PRIMARY_REPOSITORY_PATH}/DhammaEcho.xcodeproj/project.pbxproj" ]; then
  REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH}"
else
  REPO_ROOT="${FALLBACK_REPO_ROOT}"
fi

echo "=== Dhamma Echo Xcode Cloud: ci_pre_xcodebuild ==="
echo "Action: ${CI_XCODEBUILD_ACTION:-local} | CI_BUILD_NUMBER: ${CI_BUILD_NUMBER:-unset}"

case "${CI_XCODEBUILD_ACTION:-}" in
  test-without-building)
    echo "Skipping project.pbxproj updates for test-without-building."
    exit 0
    ;;
esac

PBX_PATH="${REPO_ROOT}/DhammaEcho.xcodeproj/project.pbxproj"
if [ ! -f "$PBX_PATH" ]; then
  echo "ERROR: Missing $PBX_PATH" >&2
  exit 1
fi

if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  # Offset by +10 so builds stay strictly monotonic above pre-existing App Store Connect Build 4.
  EFFECTIVE_BUILD=$(( CI_BUILD_NUMBER + 10 ))
  python3 - "$PBX_PATH" "$EFFECTIVE_BUILD" <<'PY'
import re, sys
from pathlib import Path

pbx = Path(sys.argv[1])
build_num = sys.argv[2]
text = pbx.read_text(encoding="utf-8")
updated, count = re.subn(
    r"(CURRENT_PROJECT_VERSION\s*=\s*)[^;]+(;)",
    rf"\g<1>{build_num}\2",
    text,
)
if count == 0:
    raise SystemExit("ERROR: CURRENT_PROJECT_VERSION not found in project.pbxproj")
pbx.write_text(updated, encoding="utf-8")
print(f"Updated CURRENT_PROJECT_VERSION to {build_num} ({count} occurrences)")
PY
fi

echo "=== ci_pre_xcodebuild complete ==="
