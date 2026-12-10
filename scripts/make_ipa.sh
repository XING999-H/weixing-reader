#!/usr/bin/env bash
# Package unsigned .app into an .ipa that can be signed by Sideloadly
set -euo pipefail

APP_NAME="${APP_NAME:-WeixingReader}"
VERSION="${VERSION:-1.10.0}"
BUILD_CONFIG="${BUILD_CONFIG:-Release}"
PRODUCTS_DIR="build/Build/Products/${BUILD_CONFIG}-iphoneos"
APP_PATH="${PRODUCTS_DIR}/${APP_NAME}.app"
OUT_DIR="dist"

echo "==> Checking app bundle: ${APP_PATH}"
if [ ! -d "${APP_PATH}" ]; then
  echo "ERROR: ${APP_PATH} not found, build may have failed" >&2
  exit 1
fi

rm -rf "${OUT_DIR}/Payload"
mkdir -p "${OUT_DIR}/Payload"
cp -R "${APP_PATH}" "${OUT_DIR}/Payload/"
# Remove any leftover signature so Sideloadly can re-sign the bundle
rm -rf "${OUT_DIR}/Payload/${APP_NAME}.app/_CodeSignature"
rm -f "${OUT_DIR}/Payload/${APP_NAME}.app/embedded.mobileprovision"

IPA="${OUT_DIR}/${APP_NAME}-${VERSION}-unsigned.ipa"
rm -f "${IPA}"
( cd "${OUT_DIR}" && zip -qry "$(basename "${IPA}")" Payload )
rm -rf "${OUT_DIR}/Payload"

echo "==> Created ${IPA}"
ls -lh "${IPA}"
unzip -l "${IPA}" | head -n 20