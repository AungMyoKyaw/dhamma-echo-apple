#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
BUILD_DIR="${ROOT_DIR}/build/dmg"
ARCHIVE_PATH="${BUILD_DIR}/DhammaEcho.xcarchive"
APP_PATH="${ARCHIVE_PATH}/Products/Applications/Dhamma Echo.app"
DMG_PATH="${BUILD_DIR}/Dhamma.Echo_${VERSION}_universal.dmg"
SIGN_IDENTITY="${DEVELOPER_ID_IDENTITY:-Developer ID Application: Aung Myo Kyaw (ZSQUH7GKC5)}"

mkdir -p "${BUILD_DIR}"
rm -rf "${ARCHIVE_PATH}" "${DMG_PATH}"

echo "Archiving universal macOS Release build..."
xcodebuild archive \
  -project "${ROOT_DIR}/DhammaEcho.xcodeproj" \
  -scheme DhammaEcho \
  -destination 'generic/platform=macOS' \
  -configuration Release \
  -archivePath "${ARCHIVE_PATH}" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="${SIGN_IDENTITY}" \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options runtime"

echo "Creating DMG at ${DMG_PATH}..."
STAGING_DIR="${BUILD_DIR}/staging"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_PATH}" "${STAGING_DIR}/Dhamma Echo.app"
ln -s /Applications "${STAGING_DIR}/Applications"
hdiutil create -volname "Dhamma Echo ${VERSION}" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_PATH}"
rm -rf "${STAGING_DIR}"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "Submitting DMG for notarization with profile ${NOTARY_PROFILE}..."
  xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
  xcrun stapler staple "${DMG_PATH}"
else
  echo "Skipping notarization (set NOTARY_PROFILE to notarize and staple)."
fi

SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"
echo "DMG ready: ${DMG_PATH}"
echo "SHA-256:   ${SHA256}"
