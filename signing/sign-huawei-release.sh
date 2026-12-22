#!/usr/bin/env bash
# 华为 AGC 发布签名链：发布证书(ntfylite-release.cer) + 发布 Profile(ntfylite-release.p7b) + 同一私钥(ntfylite-huawei.p12)。
# 与 sign-huawei.sh（调试链）的唯一区别是证书与 Profile；私钥相同，故换链不用换 key。
# 产物：signing/ntfylite-huawei-release-signed.hap（上传 AGC 用）
# 用法：bash signing/sign-huawei-release.sh
set -euo pipefail

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
SIGN="$PROJ/signing"
LIB="${NTFY_HM_SDK_LIB:-}"
if [ -z "$LIB" ]; then
  HDC_BIN="$(readlink -f "$(command -v hdc)" 2>/dev/null || true)"
  [ -n "$HDC_BIN" ] && LIB="$(cd "$(dirname "$HDC_BIN")" && pwd)/lib"
fi
if [ ! -f "$LIB/hap-sign-tool.jar" ]; then
  echo "hap-sign-tool.jar not found under '${LIB:-<unset>}'." >&2
  echo "Install command-line-tools, put hdc on PATH, or export NTFY_HM_SDK_LIB=<...>/toolchains/lib." >&2
  exit 1
fi

APP_P12="$SIGN/ntfylite-huawei.p12"
APP_ALIAS="ntfylite-huawei"
APP_CERT="$SIGN/ntfylite-release.cer"
PROFILE_P7B="$SIGN/ntfylite-release.p7b"
UNSIGNED="$PROJ/entry/build/default/outputs/default/entry-default-unsigned.hap"
SIGNED="$SIGN/ntfylite-huawei-release-signed.hap"

APP_PWD="$(cat "$SIGN/.keystore-pwd")"

java -jar "$LIB/hap-sign-tool.jar" sign-app \
  -mode localSign -keyAlias "$APP_ALIAS" -keyPwd "$APP_PWD" \
  -appCertFile "$APP_CERT" -profileFile "$PROFILE_P7B" \
  -inFile "$UNSIGNED" -signAlg SHA256withECDSA \
  -keystoreFile "$APP_P12" -keystorePwd "$APP_PWD" \
  -outFile "$SIGNED" -compatibleVersion 12 -signCode 1

echo "signed: $SIGNED"