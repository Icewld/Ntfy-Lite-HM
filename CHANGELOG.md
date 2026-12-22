# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.1] - 2026-12-22

### Added

- Settings → About now lists the open-source repository, license, issue
  tracker and release history as tappable links, plus a one-line privacy
  note (no account, no tracking; messages travel only through the ntfy
  server you configure)

## [1.2.0] - 2026-12-22

### Changed

- Dropped the ntfy WebSocket long connection and the dataTransfer continuous
  task (and with it the system "running data transfer task" notification);
  real-time delivery is now the Huawei doorbell push to every registered
  device, and content notifications arrive via HTTP catch-up on launch, on
  foreground resume and on doorbell tap
- The sidecar now keeps a list of push tokens and pushes the doorbell to each
  registered device instead of a single last-registered token with a global
  heartbeat skip; stale tokens are cleaned up (invalid-token failures and a
  30-day TTL)

### Removed

- `KeepAlive` continuous task / BACKGROUND running lock and the app-side
  heartbeat POST (the sidecar's `/heartbeat` endpoint stays as a no-op for
  older clients)

## [1.1.1] - 2026-12-22

### Changed

- Notification shade now carries only the doorbell push (type-0 generic text) and
  per-message content notifications; the persistent "background running"
  notification and its 60s status refresh are gone
- The dataTransfer continuous task and BACKGROUND running lock are kept, so
  background WebSocket reception (and thus content notifications) is unaffected

## [1.1.0] - 2026-12-22

### Added

- Message-list home screen with a dedicated settings page (router-based navigation)
- Multiple ntfy server subscriptions: add / edit / delete / per-server enable toggle
- In-app language switch (follow system / Simplified Chinese / English) and theme switch
  (follow system / light / dark)
- Huawei Push fallback sidecar: reference deployment under `vps/ntfy-push-sidecar/`
  (SSE subscription + heartbeat dedup + encrypted Huawei Push notification message)

### Fixed

- Notifications re-appearing on every app launch: the message store now deduplicates
  by `server|id` with persistent delete tombstones, so deleted messages stay deleted
  and cached messages are notified exactly once
- Settings page content floating in the middle of the screen: ArkUI `Scroll` centers a
  child shorter than its viewport; the content column now carries `minHeight: 100%`
- Crash when selecting the "follow system" language: `setAppPreferredLanguage('system')`
  is not a valid language tag (error 890001); the sentinel value is `'default'`. The
  call is now wrapped in `try/catch` so an invalid tag can never crash the UI thread

## [1.0.0] - 2026-12-20

### Added

- Initial release: WebSocket subscription (`<topics>/ws`) to one or more ntfy topics,
  system notifications (including `click` links), background keep-alive via
  `startBackgroundRunning(['dataTransfer'])` plus a 5-minute polling fallback,
  exponential-backoff reconnect with `since=` catch-up, 3-minute silent watchdog,
  preferences persistence, settings UI
