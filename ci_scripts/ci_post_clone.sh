#!/bin/sh
set -euo pipefail

echo "=== Dhamma Echo Xcode Cloud ci_post_clone ==="
echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
echo "Swift: $(swift --version | head -n 1)"

DB_PATH="${CI_PRIMARY_REPOSITORY_PATH}/Resources/dhamma.db"
if [ ! -s "$DB_PATH" ]; then
  echo "ERROR: Bundled Resources/dhamma.db is missing or empty!" >&2
  exit 1
fi

DB_SIZE=$(stat -f%z "$DB_PATH")
echo "Verified Resources/dhamma.db (${DB_SIZE} bytes)"
