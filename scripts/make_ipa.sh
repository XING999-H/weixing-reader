#!/usr/bin/env bash
# 鎶婃湭绛惧悕鐨?.app 鎵撴垚鍙氦缁?Sideloadly 绛惧悕鐨勬湭绛惧悕 .ipa
set -euo pipefail

APP_NAME="${APP_NAME:-WeixingReader}"
VERSION="${VERSION:-1.1.0}"
BUILD_CONFIG="${BUILD_CONFIG:-Release}"
PRODUCTS_DIR="build/Build/Products/${BUILD_CONFIG}-iphoneos"
APP_PATH="${PRODUCTS_DIR}/${APP_NAME}.app"
OUT_DIR="dist"

echo "==> 妫€鏌?.app: ${APP_PATH}"
if [ ! -d "${APP_PATH}" ]; then
  echo "鎵句笉鍒?${APP_PATH}锛屾瀯寤哄彲鑳藉け璐? >&2
  exit 1
fi

rm -rf "${OUT_DIR}/Payload"
mkdir -p "${OUT_DIR}/Payload"
cp -R "${APP_PATH}" "${OUT_DIR}/Payload/"
# 娓呮帀鍙兘娈嬬暀鐨勭鍚嶆枃浠讹紝Sideloadly 浼氶噸鏂扮鍚?rm -rf "${OUT_DIR}/Payload/${APP_NAME}.app/_CodeSignature"
rm -f "${OUT_DIR}/Payload/${APP_NAME}.app/embedded.mobileprovision"

IPA="${OUT_DIR}/${APP_NAME}-${VERSION}-unsigned.ipa"
rm -f "${IPA}"
( cd "${OUT_DIR}" && zip -qry "$(basename "${IPA}")" Payload )
rm -rf "${OUT_DIR}/Payload"

echo "==> 宸茬敓鎴?${IPA}"
ls -lh "${IPA}"
unzip -l "${IPA}" | head -n 20