#!/usr/bin/env bash
# 本地签名链：OpenHarmony 自带 CA + 自研 app 密钥。
# 产物：signing/ntfylite-signed.hap（可直接 hdc install）
# 用法：bash signing/sign.sh [device-udid]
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
OH_P12="$LIB/OpenHarmony.p12"
OH_PWD="123456"
APP_P12="$SIGN/ntfylite.p12"
APP_ALIAS="ntfylite-app"
UNSIGNED="$PROJ/entry/build/default/outputs/default/entry-default-unsigned.hap"
SIGNED="$SIGN/ntfylite-signed.hap"

mkdir -p "$SIGN/oh"
PWD_FILE="$SIGN/.keystore-pwd"
if [ ! -f "$PWD_FILE" ]; then
  openssl rand -hex 16 > "$PWD_FILE"
  chmod 600 "$PWD_FILE"
fi
APP_PWD="$(cat "$PWD_FILE")"

# 1. 导出 OpenHarmony CA 证书（幂等）
export_ca() {
  local alias="$1" out="$2"
  if [ ! -s "$out" ]; then
    keytool -exportcert -alias "$alias" -keystore "$OH_P12" -storetype PKCS12 \
      -storepass "$OH_PWD" -rfc > "$out"
  fi
}
export_ca "openharmony application root ca" "$SIGN/oh/rootca.cer"
export_ca "openharmony application ca" "$SIGN/oh/appca.cer"
export_ca "openharmony application profile debug" "$SIGN/oh/profiledebug.cer"

# 2. 自研 app 密钥 + 证书链（幂等）
if [ ! -f "$APP_P12" ]; then
  java -jar "$LIB/hap-sign-tool.jar" generate-keypair \
    -keyAlias "$APP_ALIAS" -keyPwd "$APP_PWD" -keyAlg ECC -keySize NIST-P-256 \
    -keystoreFile "$APP_P12" -keystorePwd "$APP_PWD"
fi
if [ ! -s "$SIGN/app-cert-chain.cer" ]; then
  java -jar "$LIB/hap-sign-tool.jar" generate-app-cert \
    -keyAlias "$APP_ALIAS" -keyPwd "$APP_PWD" \
    -issuer "C=CN,O=OpenHarmony,OU=OpenHarmony Team,CN=OpenHarmony Application CA" \
    -issuerKeyAlias "openharmony application ca" -issuerKeyPwd "$OH_PWD" \
    -issuerKeystoreFile "$OH_P12" -issuerKeystorePwd "$OH_PWD" \
    -subject "C=CN,O=Ning,CN=ntfylite" -validity 3650 -signAlg SHA256withECDSA \
    -keystoreFile "$APP_P12" -keystorePwd "$APP_PWD" \
    -outForm certChain -rootCaCertFile "$SIGN/oh/rootca.cer" -subCaCertFile "$SIGN/oh/appca.cer" \
    -outFile "$SIGN/app-cert-chain.cer"
fi

# 3. 生成 profile（device-ids 来自 signing/device-ids.txt，每行一个 UDID）
DEV_IDS_FILE="$SIGN/device-ids.txt"
touch "$DEV_IDS_FILE"
python3 - "$SIGN" "$DEV_IDS_FILE" <<'PYEOF'
import json, sys, time, uuid, re
sign_dir, dev_file = sys.argv[1], sys.argv[2]
leaf = ""
blocks = re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----",
                    open(sign_dir + "/app-cert-chain.cer").read(), re.S)
leaf = blocks[0] + "\n"
dev_ids = [l.strip() for l in open(dev_file) if l.strip()]
now = int(time.time())
profile = {
    "version-name": "2.0.0",
    "version-code": 2,
    "uuid": str(uuid.uuid4()),
    "validity": {"not-before": now - 86400, "not-after": now + 10 * 365 * 86400},
    "type": "debug",
    "bundle-info": {
        "developer-id": "OpenHarmony",
        "development-certificate": leaf,
        "bundle-name": "com.ning.ntfylite",
        "apl": "normal",
        "app-feature": "hos_normal_app"
    },
    "acls": {"allowed-acls": []},
    "permissions": {"restricted-permissions": []},
    "debug-info": {"device-ids": dev_ids, "device-id-type": "udid"},
    "issuer": "pki_internal"
}
open(sign_dir + "/unsigned-profile.json", "w").write(json.dumps(profile, indent=2))
PYEOF

# 4. 自研 profile 密钥 + 证书链（OH app CA 签发；sign-profile 要求链式证书）
PROFILE_P12="$SIGN/ntfylite-profile.p12"
PROFILE_ALIAS="ntfylite-profile"
if [ ! -f "$PROFILE_P12" ]; then
  java -jar "$LIB/hap-sign-tool.jar" generate-keypair \
    -keyAlias "$PROFILE_ALIAS" -keyPwd "$APP_PWD" -keyAlg ECC -keySize NIST-P-256 \
    -keystoreFile "$PROFILE_P12" -keystorePwd "$APP_PWD"
fi
if [ ! -s "$SIGN/profile-cert-chain.cer" ]; then
  java -jar "$LIB/hap-sign-tool.jar" generate-profile-cert \
    -keyAlias "$PROFILE_ALIAS" -keyPwd "$APP_PWD" \
    -issuer "C=CN,O=OpenHarmony,OU=OpenHarmony Team,CN=OpenHarmony Application CA" \
    -issuerKeyAlias "openharmony application ca" -issuerKeyPwd "$OH_PWD" \
    -issuerKeystoreFile "$OH_P12" -issuerKeystorePwd "$OH_PWD" \
    -subject "C=CN,O=Ning,CN=ntfylite-profile" -validity 3650 -signAlg SHA256withECDSA \
    -keystoreFile "$PROFILE_P12" -keystorePwd "$APP_PWD" \
    -outForm certChain -rootCaCertFile "$SIGN/oh/rootca.cer" -subCaCertFile "$SIGN/oh/appca.cer" \
    -outFile "$SIGN/profile-cert-chain.cer"
fi

# 5. 签 profile
java -jar "$LIB/hap-sign-tool.jar" sign-profile \
  -mode localSign -keyAlias "$PROFILE_ALIAS" -keyPwd "$APP_PWD" \
  -profileCertFile "$SIGN/profile-cert-chain.cer" \
  -inFile "$SIGN/unsigned-profile.json" -signAlg SHA256withECDSA \
  -keystoreFile "$PROFILE_P12" -keystorePwd "$APP_PWD" \
  -outFile "$SIGN/profile.p7b"

# 6. 签 HAP
java -jar "$LIB/hap-sign-tool.jar" sign-app \
  -mode localSign -keyAlias "$APP_ALIAS" -keyPwd "$APP_PWD" \
  -appCertFile "$SIGN/app-cert-chain.cer" -profileFile "$SIGN/profile.p7b" \
  -inFile "$UNSIGNED" -signAlg SHA256withECDSA \
  -keystoreFile "$APP_P12" -keystorePwd "$APP_PWD" \
  -outFile "$SIGNED" -compatibleVersion 12 -signCode 1

echo "signed: $SIGNED"