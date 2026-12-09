#!/usr/bin/env bash
# 把未签名的 .app 打成可交给 Sideloadly 签名的未签名 .ipa
set -euo pipefail

APP_NAME="${APP_NAME:-WeixingReader}"
VERSION="${VERSION:-1.0.0}"
BUILD_CONFIG="${BUILD_CONFIG:-Release}"
PRODUCTS_DIR="build/Build/Products/${BUILD_CONFIG}-iphoneos"
APP_PATH="${PRODUCTS_DIR}/${APP_NAME}.app"
OUT_DIR="dist"

echo "==> 检查 .app: ${APP_PATH}"
if [ ! -d "${APP_PATH}" ]; then
  echo "找不到 ${APP_PATH}，构建可能失败" >&2
  exit 1
fi

rm -rf "${OUT_DIR}/Payload"
mkdir -p "${OUT_DIR}/Payload"
cp -R "${APP_PATH}" "${OUT_DIR}/Payload/"
# 清掉可能残留的签名文件，Sideloadly 会重新签名
rm -rf "${OUT_DIR}/Payload/${APP_NAME}.app/_CodeSignature"
rm -f "${OUT_DIR}/Payload/${APP_NAME}.app/embedded.mobileprovision"

IPA="${OUT_DIR}/${APP_NAME}-${VERSION}-unsigned.ipa"
rm -f "${IPA}"
( cd "${OUT_DIR}" && zip -qry "$(basename "${IPA}")" Payload )
rm -rf "${OUT_DIR}/Payload"

echo "==> 已生成 ${IPA}"
ls -lh "${IPA}"
unzip -l "${IPA}" | head -n 20