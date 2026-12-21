# ntfy-push-sidecar

HarmonyOS 的 OS 级后台豁免只给「经过华为服务器」的推送。本 sidecar 是
ntfy-lite 的兜底通道：

- 订阅 ntfy topic（SSE）。
- 应用每 60s 向本服务 POST `/heartbeat`。心跳新鲜（<120s）说明应用的
  ntfy WebSocket 活着，消息会直接送达，**跳过推送**（去重）。
- 心跳过期（应用被冻结/杀掉）时，用与端侧共享的 AES-256 密钥加密
  `{title, body}`，走华为 Push REST（push-type 2 通知扩展消息）。
  华为服务器只见密文 + push token + 时间戳，不见明文。
- 端侧 `NtfyPushExt`（RemoteNotificationExtensionAbility）在扩展进程里
  解密并返回真实标题/内容，系统代为渲染通知。

## 部署（VPS）

```sh
scp -r ntfy-push-sidecar root@VPS:/opt/
ssh root@VPS '
  cd /opt/ntfy-push-sidecar
  cp config.example.json config.json   # 填 topic / appId / keyHex
  # sa.json = AGC 服务账号 JSON（含 client_email + private_key）
  firewall-cmd --permanent --add-port=8190/tcp && firewall-cmd --reload
  cp ntfy-push-sidecar.service /etc/systemd/system/
  systemctl daemon-reload && systemctl enable --now ntfy-push-sidecar
'
```

## 端侧约定

- 密钥：`entry/src/main/ets/push/PushSecret.ets`（gitignored），与本目录
  `config.json` 的 `keyHex` 同值。
- 密文格式：`base64( iv(16B) || AES-256-CBC-PKCS7( json{title,body} ) )`。
- token 注册：应用启动/前台时 `POST /register {"token": ...}`。