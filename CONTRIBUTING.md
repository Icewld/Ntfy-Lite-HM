# Contributing to Ntfy Lite

Thanks for your interest in improving Ntfy Lite! This document explains how to get a
build running, how the signing chain works, and the conventions this project follows.

## Prerequisites

- [DevEco Studio command-line-tools](https://developer.huawei.com/consumer/cn/download/)
  (HarmonyOS SDK + `hvigorw` + `hap-sign-tool.jar`). Any recent command-line-tools
  release works; the project builds against API 12+ and has been tested on
  HarmonyOS 7.0 (API 26).
- `hdc` from the same SDK (usually `<command-line-tools>/sdk/default/openharmony/toolchains/hdc`).
- A Java runtime (for `hap-sign-tool.jar`).
- An emulator or a HarmonyOS device for testing.

## Getting the sources to build

The push-fallback shared key lives in a gitignored file (see
[PushSecret.ets.example](entry/src/main/ets/push/PushSecret.ets.example)):

```bash
cp entry/src/main/ets/push/PushSecret.ets.example entry/src/main/ets/push/PushSecret.ets
```

The placeholder key builds fine; push fallback simply stays inert until you fill in
the same hex key on both the app and the VPS sidecar.

If `hdc` is not on your `PATH`, tell the signing scripts where the SDK toolchains
live instead of exporting anything per-session:

```bash
export NTFY_HM_SDK_LIB=/path/to/command-line-tools/sdk/default/openharmony/toolchains/lib
```

## Build

```bash
hvigorw assembleHap --no-daemon
```

## Sign

Two signing chains are provided; pick one:

- `bash signing/sign.sh [device-udid]` — the stock OpenHarmony CA chain bundled in the
  SDK. Works on emulators and some devices. Needs `keytool` (ships with a JDK).
- `bash signing/sign-huawei.sh` — Huawei AGC debug certificate/profile/keystore that
  you export from AppGallery Connect. **Required for Huawei phones**, which reject the
  OpenHarmony chain with `9568257 fail to verify pkcs7`. The certificate, profile,
  `.p12` keystore and its password stay local (gitignored); see the comments in the
  script for the exact AGC exports.

Both scripts resolve the SDK toolchains directory from `NTFY_HM_SDK_LIB` or from
`command -v hdc`, and fail with a clear message if `hap-sign-tool.jar` is missing.

## Install and test

```bash
hdc install -r signing/ntfylite-huawei-signed.hap   # or ntfylite-signed.hap
hdc shell aa start -b com.ning.ntfylite -a EntryAbility
```

There is no CI (the HarmonyOS toolchain is heavy for free runners), so please verify
by hand before opening a pull request:

1. Build and install on an emulator (or a device).
2. Add a server, send a test message (`curl -d "hi" http://<server>/<topic>`), and
   confirm the notification appears once (not again after restart).
3. Exercise the language and theme switches, including "follow system".
4. Check the About page version matches `AppScope/app.json5`.

### Tested on

| Environment | Result |
| --- | --- |
| HarmonyOS 7.0 emulator (API 26), x86_64 | full pass |
| Huawei phone, HarmonyOS 7.0 (AGC debug signing) | full pass |

## Conventions

- **Branches**: `main` is the release branch; work on short-lived feature branches and
  merge once the manual test list above passes.
- **Commits**: imperative subject line, one logical change per commit. Chinese commit
  messages are accepted; English is appreciated.
- **i18n**: every user-facing string goes through resources. `resources/base/element/string.json`
  (Simplified Chinese) and `resources/en_US/element/string.json` (English) must stay
  key-for-key identical (currently 60 keys each). CI-less project: double-check both.
- **Versions**: bump `versionName` in `AppScope/app.json5` (and `versionCode` when
  shipping) and add a `CHANGELOG.md` entry in the same commit. The About page reads the
  installed version at runtime, so there is nothing else to sync.
- **Secrets**: signing material, the push shared key and device UDIDs stay out of the
  repo (see `.gitignore`).

## Reporting issues

Use the issue templates. For connection problems, include the ntfy server version, the
transport (WebSocket URL), and `hilog` output filtered by the app package name.