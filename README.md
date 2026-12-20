# NtfyLite

HarmonyOS NEXT 上的 ntfy 推送接收客户端（只读订阅，参考 [binwiederhier/ntfy-android](https://github.com/binwiederhier/ntfy-android) 的协议用法）。

> 本仓库为公开仓库，正文中的服务器/设备地址、设备名等以占位符或泛化表示；
> 真实值与签名材料（证书/Profile/私钥）均保留在本机，不入库。

## 功能

- 订阅一个或多个 ntfy topic（逗号分隔），通过 **WebSocket**（`<topics>/ws`）实时接收消息
- 收到消息后发布系统通知；带 `click` 字段的消息点击通知可打开链接
- 后台保活：`startBackgroundRunning(['dataTransfer'])` 持续任务 + 每 5 分钟轮询兜底
- 断线自动重连（指数退避 1s→60s），重连时带 `since=` 补发离线期间缓存的消息
- 3 分钟静默看门狗：WS 连接正常但长时间无数据时强制重连
- 设置持久化（preferences），重启应用自动恢复连接
- 界面跟随系统语言（简体中文 / English，资源限定符实现，无应用内切换）

## 架构

```
entry/src/main/ets/
├── model/
│   ├── Settings.ets        # 设置模型 + preferences 存取
│   └── NtfyMessage.ets     # ntfy 消息模型（JSON 解析）
├── service/
│   ├── NtfyConnection.ets  # WS 连接、重连、轮询、看门狗、消息分发
│   ├── Notifier.ets        # 系统通知发布（去重、slotType、click wantAgent）
│   └── KeepAlive.ets       # 后台持续任务 + 状态通知
├── entryability/EntryAbility.ets  # 生命周期：权限、启动/停止连接
└── pages/Index.ets         # 设置界面 + 最近消息列表
```

## 构建 / 签名 / 安装

```bash
# 构建（需 command-line-tools 环境）
cd projects/ntfy-lite
hvigorw assembleHap --no-daemon

# 本地签名（OpenHarmony 默认证书链，见 signing/sign.sh）
bash signing/sign.sh

# 安装到模拟器/设备
hdc install -r signing/ntfylite-signed.hap
```

签名说明：`signing/sign.sh` 用 SDK 自带的 `hap-sign-tool.jar` 生成应用密钥对与证书链
（由 OpenHarmony Application CA 签发），profile 为 debug 类型。设备 UDID 列表、证书链与
私钥等签名材料属隐私，保留在本机 `signing/`，不入库；换设备需把新 UDID 加进去重签。

### 真机（华为）签名

本地 OpenHarmony 链只能过模拟器/部分设备；**华为真机只信华为签发的证书**，用本地链安装报
`9568257 fail to verify pkcs7`。真机走 AGC 手动签名路线，所需材料（调试证书、调试 Profile、
私钥 p12 + 密码）均保留在本机 `signing/`，不入库：

```bash
bash signing/sign-huawei.sh   # 产出 signing/ntfylite-huawei-signed.hap
hdc tconn <PHONE-IP>:8710 && hdc install -r signing/ntfylite-huawei-signed.hap
```

## 使用

1. 打开应用，填写服务器地址（如 `http://<LAN-SERVER>:8080`）、可选 token、topic（逗号分隔）
2. 打开"启用后台接收"，点"保存并连接"
3. 状态显示"已连接"后，向 topic 发消息即可收到系统通知：
   `curl -d "hello" http://<server>/<topic>`

## 已知限制

- **实时视图（Live View）**：第三方应用无法直接创建 `NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW`
  类型通知（SDK d.ts 限制），改用同 ID 的 BASIC_TEXT 通知每 5 分钟更新内容，效果近似。
- **开机自启**：第三方应用不能订阅 BOOT_COMPLETED，重启手机后需手动打开一次应用。
- **自签名证书服务器**：应用默认信任系统 CA；连接自签名证书服务器（如
  `https://<VPS-IP>:2586`）需先在系统设置中安装 CA 证书，或后续版本用
  `certManager.addUserCertificate` 处理。
- **dataTransfer 保活**：超过 10 分钟无流量会被系统回收，5 分钟轮询保证持续有流量。

## 测试记录（模拟器 ntfytest，HarmonyOS 7.0.0 / API 26）

- 构建、签名、安装 ✅
- 前台/后台收消息出通知 ✅
- 杀服务器 → 重连中 → 重启服务器 → 自动重连 + `since=` 补发 ✅
- 强杀重开 → 设置恢复、自动连接、补发离线消息 ✅
- 系统语言中↔英切换 → 应用 UI 跟随 ✅
- 后台 30 分钟存活 ✅（见验收记录）

## 真机测试记录（华为真机，HarmonyOS 7.0）

- 本地链安装 → `9568257 fail to verify pkcs7`（设备只信华为证书）→ 改走 AGC 手动签名
- AGC 手动签名（`sign-huawei.sh`）安装 ✅ `install bundle successfully`，`9568257` 不再出现
- `aa start` 启动 ✅；`bm dump` 确认 `appProvisionType=debug`、versionName 1.0.0
- 应用内配置公网 ntfy（`https://<VPS-IP>:8189` + topic）→ 发送测试通知，**ntfy-lite 真机收到** ✅
  （推送链路 AGC 装机→连服务器→收通知 全闭环）
- 手表经华为运动健康联动收到同一条通知 ✅（手机+电脑+手表全覆盖）