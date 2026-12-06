#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DERIVED_DIR="${PROJECT_DIR}/build/DerivedData"
PACKAGE_DIR="${PROJECT_DIR}/build/package"
OUTPUT_DIR="${PROJECT_DIR}/output"
PROJECT_FILE="${PROJECT_DIR}/FuckOSMediaBridge.xcodeproj"

cd "${PROJECT_DIR}"
rm -rf "${DERIVED_DIR}" "${PACKAGE_DIR}" "${OUTPUT_DIR}" "${PROJECT_FILE}"
mkdir -p "${OUTPUT_DIR}"

echo "::group::Generate Xcode project"
xcodegen generate --spec "${PROJECT_DIR}/project.yml"
xcodebuild -project "${PROJECT_FILE}" -list
echo "::endgroup::"

echo "::group::Build iPhone application"
xcodebuild \
  -project "${PROJECT_FILE}" \
  -scheme FuckOSMediaBridge \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "${DERIVED_DIR}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY='' \
  DEVELOPMENT_TEAM='' \
  clean build
echo "::endgroup::"

APP_PATH="${DERIVED_DIR}/Build/Products/Release-iphoneos/FuckOSMediaBridge.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "Application bundle not found: ${APP_PATH}" >&2
  exit 1
fi

# XcodeGen/Xcode can regenerate the final Info.plist and omit keys present in
# Sources/Info.plist. House Arrest requires file sharing in the packaged app.
/usr/libexec/PlistBuddy -c 'Set :UIFileSharingEnabled true' "${APP_PATH}/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c 'Add :UIFileSharingEnabled bool true' "${APP_PATH}/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :LSSupportsOpeningDocumentsInPlace true' "${APP_PATH}/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c 'Add :LSSupportsOpeningDocumentsInPlace bool true' "${APP_PATH}/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :NSPhotoLibraryUsageDescription FuckOS импортирует видео, обложки и фото для аватарок в медиатеку iPhone.' "${APP_PATH}/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c 'Add :NSPhotoLibraryUsageDescription string FuckOS импортирует видео, обложки и фото для аватарок в медиатеку iPhone.' "${APP_PATH}/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :NSPhotoLibraryAddUsageDescription FuckOS добавляет подготовленные видео, обложки и фото для аватарок в медиатеку iPhone.' "${APP_PATH}/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c 'Add :NSPhotoLibraryAddUsageDescription string FuckOS добавляет подготовленные видео, обложки и фото для аватарок в медиатеку iPhone.' "${APP_PATH}/Info.plist"

mkdir -p "${PACKAGE_DIR}/Payload"
cp -R "${APP_PATH}" "${PACKAGE_DIR}/Payload/FuckOSMediaBridge.app"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_PATH}/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${APP_PATH}/Info.plist")"
IPA_NAME="FuckOSMediaBridge-${VERSION}-${BUILD}-unsigned.ipa"

(
  cd "${PACKAGE_DIR}"
  /usr/bin/zip -qry "${OUTPUT_DIR}/${IPA_NAME}" Payload
)

shasum -a 256 "${OUTPUT_DIR}/${IPA_NAME}" > "${OUTPUT_DIR}/${IPA_NAME}.sha256"
/usr/bin/zipinfo -1 "${OUTPUT_DIR}/${IPA_NAME}" | grep -q '^Payload/FuckOSMediaBridge.app/Info.plist$'
test "$(/usr/libexec/PlistBuddy -c 'Print :UIFileSharingEnabled' "${APP_PATH}/Info.plist")" = true
test -n "$(/usr/libexec/PlistBuddy -c 'Print :NSPhotoLibraryUsageDescription' "${APP_PATH}/Info.plist")"
test -n "$(/usr/libexec/PlistBuddy -c 'Print :NSPhotoLibraryAddUsageDescription' "${APP_PATH}/Info.plist")"

echo "IPA_PATH=${OUTPUT_DIR}/${IPA_NAME}" >> "${GITHUB_ENV:-/dev/null}"
echo "IPA_NAME=${IPA_NAME}" >> "${GITHUB_ENV:-/dev/null}"
echo "Built ${OUTPUT_DIR}/${IPA_NAME}"

