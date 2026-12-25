#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="${1:-$ROOT_DIR/../dhamma-echo}"

if [ ! -f "$SRC_DIR/resources/dhamma.db" ]; then
  echo "Source dhamma.db not found at $SRC_DIR/resources/dhamma.db" >&2
  exit 1
fi

mkdir -p "$ROOT_DIR/Resources/Teachers" "$ROOT_DIR/Resources/Fonts"
cp "$SRC_DIR/resources/dhamma.db" "$ROOT_DIR/Resources/dhamma.db"
cp "$SRC_DIR/assets/fonts/source-serif-4-latin.ttf" "$ROOT_DIR/Resources/Fonts/"
cp "$SRC_DIR/assets/teachers/"*.jpg "$ROOT_DIR/Resources/Teachers/"
cp "$SRC_DIR/assets/teachers/"*.png "$ROOT_DIR/Resources/Teachers/"
if [ ! -d "$ROOT_DIR/Resources/AppIcon.icon" ]; then
  echo "Warning: Resources/AppIcon.icon not found; skipping legacy icon sync" >&2
fi
echo "Synced dhamma.db, fonts, and portraits from $SRC_DIR"
