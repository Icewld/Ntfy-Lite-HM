# Ntfy Lite

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[中文](README.zh-CN.md)

A lightweight [ntfy](https://ntfy.sh) client for **HarmonyOS NEXT**, written in ArkTS.
Subscribe to one or more ntfy topics; a tiny self-hosted sidecar pushes a Huawei doorbell
to every registered device and the app catches up the message content over HTTP —
no account, no cloud, your server only.

Protocol usage follows [binwiederhier/ntfy-android](https://github.com/binwiederhier/ntfy-android).

<p align="center">
  <img src="docs/screenshots/home-en.png" width="280" alt="Home screen: message list with connected status" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/settings-en.png" width="280" alt="Settings screen: servers, language, theme" />
</p>

## Features

- **Multiple servers** — add, edit, delete and toggle ntfy servers independently;
  comma-separated topics per server
- **Real-time doorbell push** — the self-hosted sidecar (`vps/ntfy-push-sidecar/`) subscribes
  to your topic via SSE and pushes a Huawei Push doorbell to every registered device; the app
  catches up content on launch, on foreground resume and on doorbell tap, with a 60-second
  poll as fallback. Huawei's servers carry only the generic doorbell line, never your content
- **System notifications** on arrival; messages with a `click` field open the link
  when the notification is tapped
- **Exactly-once behavior** — messages are persisted with delete tombstones, so a
  notification never re-appears after restart and a deleted message stays deleted
- **No background task** — nothing for the system to freeze or recycle: delivery is
  doorbell + HTTP catch-up, so even a killed app still receives doorbells
- **In-app language and theme** — follow system / 简体中文 / English and
  follow system / light / dark, persisted across restarts
- **Optional encrypted mode** — an AES-256 notification pipeline (sidecar `pushType` 6/2)
  is kept dormant for setups that prefer ciphertext through Huawei's servers

## Known limitations

- **Live View**: third-party apps cannot create
  `NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW` notifications (SDK d.ts restriction); the
  app posts ordinary content notifications instead.
- **Boot start**: third-party apps cannot subscribe to `BOOT_COMPLETED`; open the app
  once after a reboot.
- **Self-signed servers**: the system CA store is trusted by default; for a
  self-signed certificate install the CA in system settings first.

## Architecture

```
entry/src/main/ets/
├── entryability/EntryAbility.ets   # lifecycle: permissions, language, hub init
├── model/
│   ├── Settings.ets                # server + app preferences model, preferences I/O
│   ├── MessageStore.ets            # message persistence with dedup tombstones
│   ├── NtfyMessage.ets             # ntfy message model (JSON parsing)
│   └── ConnStatus.ets              # per-server connection state
├── pages/
│   ├── Index.ets                   # home: message list
│   └── SettingsPage.ets            # servers, language, theme, about
├── push/                           # Huawei Push: doorbell delivery (+ dormant encrypted mode)
│   ├── NtfyPushExt.ets             # RemoteNotificationExtensionAbility
│   ├── PushBackground.ets          # background push registration
│   ├── PushCrypto.ets              # AES-256 decryption of sidecar payloads
│   ├── PushRegister.ets            # push token plumbing
│   └── PushSecret.ets.example      # shared key template (copy + fill)
├── service/
│   ├── NtfyHub.ets                 # multi-server lifecycle
│   ├── NtfyConnection.ets          # HTTP polling, catch-up, per-server status
│   └── Notifier.ets                # system notification publishing
vps/ntfy-push-sidecar/              # doorbell bridge: SSE + Huawei Push REST
```

## Quickstart

Prerequisites: [HarmonyOS command-line-tools](https://developer.huawei.com/consumer/cn/download/)
(SDK, `hvigorw`, `hap-sign-tool.jar`), a JDK, and `hdc` from the same SDK.
See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

```bash
git clone https://github.com/Icewld/Ntfy-Lite-HM.git
cd Ntfy-Lite-HM

# the shared push key is gitignored; start from the template
cp entry/src/main/ets/push/PushSecret.ets.example entry/src/main/ets/push/PushSecret.ets

# if hdc is not on PATH, point the signing scripts at the SDK:
export NTFY_HM_SDK_LIB=/path/to/command-line-tools/sdk/default/openharmony/toolchains/lib

hvigorw assembleHap --no-daemon

# sign for an emulator / OpenHarmony devices:
bash signing/sign.sh
hdc install -r signing/ntfylite-signed.hap

# or for Huawei phones (AGC debug certificate + profile, kept local):
bash signing/sign-huawei.sh
hdc install -r signing/ntfylite-huawei-signed.hap
```

## Usage

1. Open **Settings**, add a server (`host:port` or `https://host`), optional token and
   comma-separated topics, then enable it.
2. Once the status shows connected, publish a test message:
   `curl -d "hello" https://your-server/your-topic`
3. The notification appears on the device; tap it to open the message's `click` link.

Language and theme switches take effect on the next app start (platform semantics for
per-app language).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Please run the manual test checklist there
before opening a pull request — the project has no CI.

## Acknowledgements

Ntfy Lite was built with the assistance of an AI coding agent (猫猫, running on
DeepSeek Harness); design, testing and releases were directed by the author.

## License

[Apache-2.0](LICENSE) © 2026 Icewld
