#!/usr/bin/env bash
# 华为 AGC 签名链：调试证书(ntfylite-huawei.cer) + 调试 Profile(ntfylite-huawei.p7b) + 自研私钥(ntfylite-huawei.p12)。
# 与 sign.sh（本地 OpenHarmony 链）的区别：证书/Profile 由华为签发，真机才认。
# 产物：signing/ntfylite-huawei-signed.hap（可直接 hdc install）
# 用法：bash signing/sign-huawei.sh
set -euo pipefail

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
SIGN="$PROJ/signing"
# Resolve the SDK toolchains lib dir: env override first, then derive from hdc.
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
APP_CERT="$SIGN/ntfylite-huawei.cer"
PROFILE_P7B="$SIGN/ntfylite-huawei.p7b"
UNSIGNED="$PROJ/entry/build/default/outputs/default/entry-default-unsigned.hap"
SIGNED="$SIGN/ntfylite-huawei-signed.hap"

APP_PWD="$(cat "$SIGN/.keystore-pwd")"

java -jar "$LIB/hap-sign-tool.jar" sign-app \
  -mode localSign -keyAlias "$APP_ALIAS" -keyPwd "$APP_PWD" \
  -appCertFile "$APP_CERT" -profileFile "$PROFILE_P7B" \
  -inFile "$UNSIGNED" -signAlg SHA256withECDSA \
  -keystoreFile "$APP_P12" -keystorePwd "$APP_PWD" \
  -outFile "$SIGNED" -compatibleVersion 12 -signCode 1

echo "signed: $SIGNED"