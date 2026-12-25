#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
OUT_DIR="${OUT_DIR:-/tmp/DhammaEcho-DMG}"
BUILD_DIR="${OUT_DIR}/build"
ARCHIVE_PATH="${BUILD_DIR}/DhammaEcho.xcarchive"
APP_PATH="${ARCHIVE_PATH}/Products/Applications/Dhamma Echo.app"
WIDGET_APPEX="${APP_PATH}/Contents/PlugIns/DhammaEchoMacWidgets.appex"
DMG_PATH="${OUT_DIR}/Dhamma.Echo_${VERSION}_universal.dmg"
SIGN_IDENTITY="${DEVELOPER_ID_IDENTITY:-Developer ID Application: Aung Myo Kyaw (ZSQUH7GKC5)}"
TEAM_ID="${DEVELOPMENT_TEAM:-ZSQUH7GKC5}"

mkdir -p "${OUT_DIR}" "${BUILD_DIR}"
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
  CODE_SIGN_ALLOW_ENTITLEMENTS_MODIFICATION=YES \
  CODE_SIGNING_ALLOWED=NO

# Choose Developer ID entitlements (omit unprovisioned iCloud/APS keys unless a matching profile exists).
OUTER_ENTITLEMENTS="${ROOT_DIR}/Apps/DhammaEcho/DhammaEcho-macOS-DeveloperID.entitlements"
RENDERED_ENTITLEMENTS="${BUILD_DIR}/DhammaEcho-macOS-DeveloperID.rendered.plist"
sed "s/\$(TeamIdentifierPrefix)/${TEAM_ID}./g" "${OUTER_ENTITLEMENTS}" > "${RENDERED_ENTITLEMENTS}"

WIDGET_ENTITLEMENTS="${ROOT_DIR}/Apps/DhammaEcho/DhammaEcho-macOS-DeveloperID.entitlements"
if [ -f "${ROOT_DIR}/Apps/DhammaEchoWidgets/DhammaEchoWidgets-macOS.entitlements" ]; then
  WIDGET_ENTITLEMENTS="${BUILD_DIR}/DhammaEchoWidgets-macOS.rendered.plist"
  sed "s/\$(TeamIdentifierPrefix)/${TEAM_ID}./g" \
    "${ROOT_DIR}/Apps/DhammaEchoWidgets/DhammaEchoWidgets-macOS.entitlements" > "${WIDGET_ENTITLEMENTS}"
fi

# Re-sign inside-out with Developer ID + hardened runtime + secure timestamp.
if [ -d "${WIDGET_APPEX}" ]; then
  echo "Signing embedded widget extension..."
  codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
    --entitlements "${WIDGET_ENTITLEMENTS}" "${WIDGET_APPEX}"
fi

echo "Signing Dhamma Echo.app with profile-free Developer ID entitlements..."
codesign --force --options runtime --timestamp --sign "${SIGN_IDENTITY}" \
  --entitlements "${RENDERED_ENTITLEMENTS}" "${APP_PATH}"
codesign --verify --deep --strict "${APP_PATH}"

echo "Creating DMG at ${DMG_PATH}..."
STAGING_DIR="${BUILD_DIR}/staging"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_PATH}" "${STAGING_DIR}/Dhamma Echo.app"
ln -s /Applications "${STAGING_DIR}/Applications"
hdiutil create -volname "Dhamma Echo ${VERSION}" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_PATH}"
rm -rf "${STAGING_DIR}"

codesign --force --timestamp --sign "${SIGN_IDENTITY}" "${DMG_PATH}"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "Submitting DMG for notarization with profile ${NOTARY_PROFILE}..."
  xcrun notarytool submit "${DMG_PATH}" --keychain-profile "${NOTARY_PROFILE}" --wait
  xcrun stapler staple "${DMG_PATH}"
  spctl -a -t open --context context:primary-signature -v "${DMG_PATH}"
elif [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ]; then
  KEY_PATH="${ASC_KEY_PATH:-${HOME}/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
  echo "Submitting DMG for notarization with ASC API key ${ASC_KEY_ID}..."
  xcrun notarytool submit "${DMG_PATH}" \
    --key "${KEY_PATH}" --key-id "${ASC_KEY_ID}" --issuer "${ASC_ISSUER_ID}" --wait
  xcrun stapler staple "${DMG_PATH}"
  spctl -a -t open --context context:primary-signature -v "${DMG_PATH}"
else
  echo "Skipping notarization (set NOTARY_PROFILE or ASC_KEY_ID + ASC_ISSUER_ID to notarize and staple)."
fi

SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"
echo "DMG ready: ${DMG_PATH}"
echo "SHA-256:   ${SHA256}"
