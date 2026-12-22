# Privacy Policy / 隐私政策

**ntfy-lite** (package `com.ning.ntfylite`) — last updated: 2026-12-22

## English

ntfy-lite is a client for [ntfy](https://ntfy.sh), a publish–subscribe notification
transport. It is deliberately minimal about data:

- **What the app stores.** The ntfy server URL(s), topic subscriptions, and display
  preferences you configure are stored locally on your device (app storage). Nothing
  is synced to the vendor and there is no account.
- **What the app sends.** The app connects only to the ntfy server(s) you configure
  (for example a self-hosted server or `https://ntfy.sh`). Subscribed topics are
  fetched over HTTP(S)/WebSocket from that server. No analytics, no ads, no
  third-party SDKs, no crash-reporting service are bundled.
- **Notifications.** Message content passes through your configured ntfy server on
  its way to the device; the server operator can therefore see subscribed topics
  and message payloads.
- **Permissions.** The app declares network access (`ohos.permission.INTERNET`) and
  background-run permissions (`KEEP_BACKGROUND_RUNNING`, `RUNNING_LOCK`,
  `BACKGROUND_MANAGER_POWER_SAVE_MODE`) so subscriptions keep polling while the app
  is in the background; notification permission is requested at runtime to display
  messages. No contacts, location, camera, or microphone access.
- **Children.** The app contains no user-generated content and no in-app purchases.
- **Changes.** Updates to this policy will be published at this URL with a new
  "last updated" date.
- **Contact.** Open an issue at
  <https://github.com/Icewld/Ntfy-Lite-HM/issues>.

## 中文

ntfy-lite 是 [ntfy](https://ntfy.sh)（发布–订阅消息传输）的客户端，在数据收集上
刻意保持极简：

- **本地存储。** 你配置的 ntfy 服务器地址、订阅主题与显示偏好仅保存在设备本机
  应用存储中；不同步到厂商侧，也没有账号体系。
- **网络行为。** 应用只连接你自己配置的 ntfy 服务器（例如自建服务器或
  `https://ntfy.sh`），通过 HTTP(S)/WebSocket 拉取订阅主题。不内置统计、广告、
  第三方 SDK 或崩溃上报服务。
- **通知内容。** 消息内容经你配置的服务器中转到设备，服务器运营方因此可见订阅
  主题与消息正文。
- **权限。** 声明网络权限（`ohos.permission.INTERNET`）与后台运行权限
  （`KEEP_BACKGROUND_RUNNING`、`RUNNING_LOCK`、`BACKGROUND_MANAGER_POWER_SAVE_MODE`），
  用于应用退到后台后继续轮询订阅；通知权限在运行时申请以展示消息。不访问通讯录、
  位置、相机、麦克风。
- **儿童。** 无用户生成内容，无应用内购买。
- **变更。** 本政策更新后会在此 URL 发布并标注新的更新日期。
- **联系。** 可在 <https://github.com/Icewld/Ntfy-Lite-HM/issues> 提交 issue。