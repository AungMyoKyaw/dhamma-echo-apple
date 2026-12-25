#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FALLBACK_REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-${FALLBACK_REPO_ROOT}}"

echo "=== Dhamma Echo Xcode Cloud: ci_post_clone ==="
echo "Repo Root: ${REPO_ROOT}"
echo "Workflow:  ${CI_WORKFLOW:-local}"
echo "Build #:   ${CI_BUILD_NUMBER:-local}"
echo "Xcode:     $(xcodebuild -version | tr '\n' ' ')"
echo "Swift:     $(swift --version | head -n 1)"

DB_PATH="${REPO_ROOT}/Resources/dhamma.db"
if [ ! -s "$DB_PATH" ]; then
  echo "ERROR: Bundled Resources/dhamma.db is missing or empty!" >&2
  exit 1
fi

DB_SIZE=$(stat -f%z "$DB_PATH")
echo "Verified Resources/dhamma.db (${DB_SIZE} bytes)"

echo "--- Running DhammaCore unit tests ---"
swift test --package-path "${REPO_ROOT}/Packages/DhammaCore"

if command -v swiftlint >/dev/null 2>&1; then
  echo "--- Running SwiftLint (--strict) ---"
  (cd "${REPO_ROOT}" && swiftlint lint --strict)
fi
echo "=== ci_post_clone complete ==="
