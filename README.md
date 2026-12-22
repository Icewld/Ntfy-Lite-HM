# Ntfy Lite

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[中文](README.zh-CN.md)

A lightweight [ntfy](https://ntfy.sh) client for **HarmonyOS NEXT**, written in ArkTS.
Subscribe to one or more ntfy topics over WebSocket and receive system notifications —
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
- **Real-time over WebSocket** (`<topics>/ws`), with exponential-backoff reconnect
  (1s→60s) and `since=` catch-up of messages published while offline
- **System notifications** on arrival; messages with a `click` field open the link
  when the notification is tapped
- **Exactly-once behavior** — messages are persisted with delete tombstones, so a
  notification never re-appears after restart and a deleted message stays deleted
- **Background keep-alive** — `startBackgroundRunning(['dataTransfer'])` continuous
  task plus a 5-minute polling fallback; 3-minute silent-watchdog forces a reconnect
  when the WebSocket is open but idle
- **In-app language and theme** — follow system / 简体中文 / English and
  follow system / light / dark, persisted across restarts
- **Optional Huawei Push fallback** — a small VPS sidecar (`vps/ntfy-push-sidecar/`)
  subscribes to your topic via SSE and, when the app is frozen or killed, delivers an
  encrypted notification through Huawei Push; Huawei's servers see ciphertext, never
  plaintext

## Known limitations

- **Live View**: third-party apps cannot create
  `NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW` notifications (SDK d.ts restriction); the
  app approximates it with same-ID text notifications refreshed every 5 minutes.
- **Boot start**: third-party apps cannot subscribe to `BOOT_COMPLETED`; open the app
  once after a reboot.
- **Self-signed servers**: the system CA store is trusted by default; for a
  self-signed certificate install the CA in system settings first.
- **dataTransfer reclaim**: the system reclaims the continuous task after ~10 minutes
  without traffic; the 5-minute poll keeps traffic flowing.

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
├── push/                           # Huawei Push fallback (sidecar protocol)
│   ├── NtfyPushExt.ets             # RemoteNotificationExtensionAbility
│   ├── PushBackground.ets          # background push registration
│   ├── PushCrypto.ets              # AES-256 decryption of sidecar payloads
│   ├── PushRegister.ets            # push token plumbing
│   └── PushSecret.ets.example      # shared key template (copy + fill)
├── service/
│   ├── NtfyHub.ets                 # multi-server lifecycle
│   ├── NtfyConnection.ets          # WebSocket, reconnect, polling, watchdog
│   ├── Notifier.ets                # system notification publishing
│   └── KeepAlive.ets               # background continuous task
vps/ntfy-push-sidecar/              # fallback bridge: SSE + Huawei Push REST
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

## License

[Apache-2.0](LICENSE) © 2026 Icewld