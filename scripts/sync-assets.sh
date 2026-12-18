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
sips -z 1024 1024 "$SRC_DIR/icons/app-icon.png" --out "$ROOT_DIR/Apps/DhammaEcho/Assets.xcassets/AppIcon.appiconset/AppIcon.png" >/dev/null
sips -z 512 512 "$SRC_DIR/icons/app-icon.png" --out "$ROOT_DIR/Apps/DhammaEcho/Assets.xcassets/AppIcon.appiconset/AppIcon-512.png" >/dev/null
cp "$ROOT_DIR/Apps/DhammaEcho/Assets.xcassets/AppIcon.appiconset/AppIcon.png" "$ROOT_DIR/Apps/DhammaEchoWatch/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
echo "Synced dhamma.db, fonts, portraits, and icons from $SRC_DIR"
