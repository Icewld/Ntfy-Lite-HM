# Ntfy Lite

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[English](README.md)

运行在 **HarmonyOS NEXT** 上的轻量 [ntfy](https://ntfy.sh) 客户端（ArkTS 编写）。
订阅一个或多个 ntfy topic；一个自托管的小 sidecar 把华为门铃推到每一台注册设备，
应用再用 HTTP 补齐消息内容——无账号、无云端，只有你自己的服务器。

协议用法参考 [binwiederhier/ntfy-android](https://github.com/binwiederhier/ntfy-android)。

<p align="center">
  <img src="docs/screenshots/home-en.png" width="280" alt="主界面：消息列表与连接状态" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/settings-en.png" width="280" alt="设置页：服务器、语言、主题" />
</p>

## 功能

- **多服务器**——独立添加、编辑、删除、开关各台 ntfy 服务器；每台可填逗号分隔的多个 topic
- **门铃实时推送**——自托管 sidecar（`vps/ntfy-push-sidecar/`）经 SSE 订阅你的 topic，
  向每台注册设备推一条华为 Push 门铃；应用在启动、回前台、点门铃时补拉内容，
  另有 60 秒轮询兜底。华为服务器只见到通用门铃文案，见不到消息内容
- **系统通知**——收到消息即发布通知；带 `click` 字段的消息点击通知可打开链接
- **恰一次语义**——消息持久化并带删除墓碑：重启不重弹、删除不复活
- **无后台任务**——系统没有可冻结、可回收的持续任务：送达 = 门铃 + HTTP 补拉，
  应用被杀死也照样收门铃
- **应用内语言与主题**——跟随系统 / 简体中文 / English，跟随系统 / 浅色 / 深色，重启保持
- **可选加密模式**——保留一条休眠的 AES-256 通知管线（sidecar `pushType` 6/2），
  供偏好「华为服务器只见密文」的部署启用

## 已知限制

- **实况窗（Live View）**：第三方应用无法直接创建
  `NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW` 通知（SDK d.ts 限制），消息改以普通
  内容通知送达。
- **开机自启**：第三方应用不能订阅 `BOOT_COMPLETED`；重启手机后需手动打开一次应用。
- **自签名证书服务器**：默认信任系统 CA；自签名证书需先在系统设置中安装 CA。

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
├── push/                           # 华为推送：门铃送达（+ 休眠的加密模式）
│   ├── NtfyPushExt.ets             # RemoteNotificationExtensionAbility
│   ├── PushBackground.ets          # 后台推送注册
│   ├── PushCrypto.ets              # 休眠加密模式的 AES-256 解密
│   ├── PushRegister.ets            # push token 链路
│   └── PushSecret.ets.example      # 共享密钥模板（复制后填写）
├── service/
│   ├── NtfyHub.ets                 # 多服务器生命周期
│   ├── NtfyConnection.ets          # HTTP 轮询、补拉、每服务器状态
│   └── Notifier.ets                # 系统通知发布
vps/ntfy-push-sidecar/              # 门铃桥：SSE + 华为 Push REST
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

## 致谢

本项目在 AI 编码助手「猫猫」（DeepSeek Harness）协助下完成；设计、测试与发布由作者把关。

## 许可证

[Apache-2.0](LICENSE) © 2026 Icewld
