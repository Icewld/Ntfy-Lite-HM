# Ntfy Lite

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[English](README.md)

运行在 **HarmonyOS NEXT** 上的轻量 [ntfy](https://ntfy.sh) 客户端（ArkTS 编写）。
通过 WebSocket 订阅一个或多个 ntfy topic，接收系统通知——无账号、无云端，只有你自己的服务器。

协议用法参考 [binwiederhier/ntfy-android](https://github.com/binwiederhier/ntfy-android)。

<p align="center">
  <img src="docs/screenshots/home-en.png" width="280" alt="主界面：消息列表与连接状态" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/settings-en.png" width="280" alt="设置页：服务器、语言、主题" />
</p>

## 功能

- **多服务器**——独立添加、编辑、删除、开关各台 ntfy 服务器；每台可填逗号分隔的多个 topic
- **WebSocket 实时接收**（`<topics>/ws`），断线指数退避重连（1s→60s），重连带 `since=`
  补发离线期间发布的消息
- **系统通知**——收到消息即发布通知；带 `click` 字段的消息点击通知可打开链接
- **恰一次语义**——消息持久化并带删除墓碑：重启不重弹、删除不复活
- **后台保活**——`startBackgroundRunning(['dataTransfer'])` 持续任务 + 5 分钟轮询兜底；
  3 分钟静默看门狗在连接空闲时强制重连
- **应用内语言与主题**——跟随系统 / 简体中文 / English，跟随系统 / 浅色 / 深色，重启保持
- **可选华为推送兜底**——VPS sidecar（`vps/ntfy-push-sidecar/`）经 SSE 订阅 topic，
  应用被冻结或杀死时改用华为 Push 送达加密通知；华为服务器只见密文，不见明文

## 已知限制

- **实况窗（Live View）**：第三方应用无法直接创建
  `NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW` 通知（SDK d.ts 限制），改用同 ID 文本通知
  每 5 分钟刷新内容近似实现。
- **开机自启**：第三方应用不能订阅 `BOOT_COMPLETED`；重启手机后需手动打开一次应用。
- **自签名证书服务器**：默认信任系统 CA；自签名证书需先在系统设置中安装 CA。
- **dataTransfer 回收**：持续任务约 10 分钟无流量会被系统回收；5 分钟轮询保证持续有流量。

## 架构

```
entry/src/main/ets/
├── entryability/EntryAbility.ets   # 生命周期：权限、语言、hub 初始化
├── model/
│   ├── Settings.ets                # 服务器 + 应用偏好模型、preferences 存取
│   ├── MessageStore.ets            # 消息持久化 + 去重墓碑
│   ├── NtfyMessage.ets             # ntfy 消息模型（JSON 解析）
│   └── ConnStatus.ets              # 每服务器连接状态
├── pages/
│   ├── Index.ets                   # 主界面：消息列表
│   └── SettingsPage.ets            # 服务器、语言、主题、关于
├── push/                           # 华为推送兜底（sidecar 协议）
│   ├── NtfyPushExt.ets             # RemoteNotificationExtensionAbility
│   ├── PushBackground.ets          # 后台推送注册
│   ├── PushCrypto.ets              # sidecar 载荷 AES-256 解密
│   ├── PushRegister.ets            # push token 链路
│   └── PushSecret.ets.example      # 共享密钥模板（复制后填写）
├── service/
│   ├── NtfyHub.ets                 # 多服务器生命周期
│   ├── NtfyConnection.ets          # WebSocket、重连、轮询、看门狗
│   ├── Notifier.ets                # 系统通知发布
│   └── KeepAlive.ets               # 后台持续任务
vps/ntfy-push-sidecar/              # 兜底桥：SSE + 华为 Push REST
```

## 快速开始

前提：[HarmonyOS command-line-tools](https://developer.huawei.com/consumer/cn/download/)
（SDK、`hvigorw`、`hap-sign-tool.jar`）、JDK、同 SDK 的 `hdc`。详见
[CONTRIBUTING.md](CONTRIBUTING.md)。

```bash
git clone https://github.com/Icewld/Ntfy-Lite-HM.git
cd Ntfy-Lite-HM

# 共享推送密钥不入库，从模板复制
cp entry/src/main/ets/push/PushSecret.ets.example entry/src/main/ets/push/PushSecret.ets

# hdc 不在 PATH 上时，给签名脚本指定 SDK：
export NTFY_HM_SDK_LIB=/path/to/command-line-tools/sdk/default/openharmony/toolchains/lib

hvigorw assembleHap --no-daemon

# 模拟器 / OpenHarmony 设备签名：
bash signing/sign.sh
hdc install -r signing/ntfylite-signed.hap

# 或华为真机签名（AGC 调试证书 + Profile，材料保留本机）：
bash signing/sign-huawei.sh
hdc install -r signing/ntfylite-huawei-signed.hap
```

## 使用

1. 打开**设置**，添加服务器（`host:port` 或 `https://host`）、可选 token 与逗号分隔的
   topic，然后启用。
2. 状态显示已连接后发测试消息：`curl -d "hello" https://your-server/your-topic`
3. 设备收到系统通知；点击通知打开消息的 `click` 链接。

语言与主题切换在下次启动应用时生效（平台对应用级语言的语义如此）。

## 参与贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md)。项目没有 CI，提 PR 前请按其中的手动测试清单跑一遍。

## 许可证

[Apache-2.0](LICENSE) © 2026 Icewld