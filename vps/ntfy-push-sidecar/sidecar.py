#!/usr/bin/env python3
"""ntfy -> Huawei Push Kit fallback sidecar (encrypted payloads).

Subscribes to an ntfy topic over SSE. When the app's heartbeat is stale
(app frozen or killed by the OS), encrypts the message with AES-256-CBC
(key shared with the app; Huawei only sees ciphertext + token + timestamps)
and delivers it as Huawei Push. pushType selects the route:

  0 = notification message (system renders notification.* verbatim;
      plaintext visible to the cloud and the OS)
  2 = notification-extension message (needs the merchant benefit)
  6 = background message (encrypted; the app only sees it when the
      system wakes it -- delayed or deferred until app start)
  dual = a type-0 "doorbell" with generic text (bellTitle/bellBody),
      immediate even when the app is frozen/killed. The full message list
      is fetched by the app over WS/poll when it wakes, so no type-6
      payload is sent. (Historically dual also carried a type-6 encrypted
      message, dropped 2026-12-21.)

When the app heartbeat is fresh, the app already receives the message over
its ntfy WebSocket connection, so the push is skipped (dedup).

Config: config.json next to this file (see config.example.json).

HTTP endpoints (listenPort, default 8190):
  POST /register   {"token": "<push token>"}
  POST /heartbeat  {}
  GET  /status
  POST /test       {"title":..., "body":...}  force a push now
"""
import base64
import json
import os
import subprocess
import threading
import time
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, "config.json")) as f:
    CFG = json.load(f)

FRESH_S = 120          # heartbeat newer than this => app alive, skip push
TOKEN_FILE = os.path.join(HERE, "token.txt")   # persist push token across restarts
TOKEN_URL = "https://oauth-login.cloud.huawei.com/oauth2/v3/token"
PUSH_URL = "https://push-api.cloud.huawei.com/v3/{}/messages:send"

_lock = threading.Lock()
last_hb = 0.0
push_token = ""
_hw_token = ("", 0.0)   # (access_token, expires_at)
last_push = None


def log(*a):
    print(time.strftime("%m-%d %H:%M:%S"), *a, flush=True)


def b64url(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def openssl(args, stdin: bytes = b"") -> bytes:
    return subprocess.run(["openssl"] + args, input=stdin,
                          capture_output=True, check=True).stdout


def huawei_token() -> str:
    """Service-account JWT (new-format credential), used directly as Bearer.

    Header {kid=key_id, typ=JWT, alg=PS256}; payload {aud=token endpoint,
    iss=sub_account, iat, exp=iat+3600}; signed SHA256withRSA/PSS.
    Per Huawei docs the JWT itself goes into Authorization (no oauth exchange).
    Cached until 60s before its own expiry.
    """
    global _hw_token
    now = time.time()
    if _hw_token[0] and _hw_token[1] > now + 60:
        return _hw_token[0]
    with open(CFG["saPath"]) as f:
        sa = json.load(f)
    pem_path = os.path.join(HERE, "sa.pem")
    with open(pem_path, "w") as f:
        f.write(sa["private_key"])
    os.chmod(pem_path, 0o600)
    header = b64url(json.dumps({
        "kid": sa["key_id"], "typ": "JWT", "alg": "PS256",
    }).encode())
    payload = b64url(json.dumps({
        "aud": TOKEN_URL,
        "iss": sa["sub_account"],
        "iat": int(now),
        "exp": int(now) + 3600,
    }).encode())
    signing_input = header + "." + payload
    sig = openssl(["dgst", "-sha256", "-sign", pem_path,
                   "-sigopt", "rsa_padding_mode:pss",
                   "-sigopt", "rsa_pss_saltlen:32",
                   "-sigopt", "rsa_mgf1_md:sha256"], signing_input.encode())
    jwt = signing_input + "." + b64url(sig)
    _hw_token = (jwt, now + 3540)
    log("huawei JWT refreshed (kid=%s...)" % sa["key_id"][:8])
    return jwt


def encrypt(text: str) -> str:
    iv = os.urandom(16)
    ct = openssl(["enc", "-aes-256-cbc", "-K", CFG["keyHex"], "-iv",
                  iv.hex(), "-in", "-"], text.encode())
    return base64.b64encode(iv + ct).decode()


def _push(ptype: str, payload: dict):
    """POST one message to the v3 scenario API; ptype goes in the header."""
    project_id = CFG.get("projectId") or CFG.get("appId") or ""
    req = urllib.request.Request(
        PUSH_URL.format(project_id), data=json.dumps(payload).encode(),
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer " + huawei_token(),
            "push-type": ptype,
        })
    global last_push
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            resp = r.read().decode()
        last_push = time.time()
        log("push[%s] sent:" % ptype, resp[:200])
    except Exception as e:
        detail = e.read().decode() if hasattr(e, "read") else str(e)
        log("push[%s] failed:" % ptype, detail[:300])


def send_push(title: str, body: str):
    global last_push
    if not push_token:
        log("push skipped: no token registered yet")
        return
    project_id = CFG.get("projectId") or CFG.get("appId") or ""
    if not project_id or not os.path.exists(CFG["saPath"]):
        log("push skipped: projectId/service account not configured yet")
        return
    ct = encrypt(json.dumps({"title": title, "body": body}, ensure_ascii=False))
    ptype = str(CFG.get("pushType", "2"))
    testmsg = bool(CFG.get("testMessage", True))
    ttl = int(CFG.get("pushTtl", 86400))

    def make_payload(inner: dict) -> dict:
        return {"payload": inner, "target": {"token": [push_token]}}

    if ptype == "dual":
        # Doorbell: type-0 notification with fixed generic text -- the
        # system renders it even when the app is frozen/killed. The full
        # message list is fetched by the app when it wakes (WS + poll),
        # so no type-6 payload is needed anymore.
        bell = {
            "title": CFG.get("bellTitle", "NtfyLite"),
            "body": CFG.get("bellBody", "ntfy 有新通知"),
            "clickAction": {"actionType": 0},
        }
        cat = CFG.get("pushCategory")
        if cat:
            bell["category"] = cat
        p0 = make_payload({"notification": bell})
        p0["pushOptions"] = {"testMessage": testmsg, "ttl": ttl}
        _push("0", p0)
        return

    # single-type probing routes (0 / 2 / 6)
    inner = {"extraData": ct}
    if ptype in ("0", "2"):
        notif = {
            "title": (title or "NtfyLite") if ptype == "0" else "NtfyLite",
            "body": (body or CFG.get("placeholderBody", "新消息")) if ptype == "0"
            else CFG.get("placeholderBody", "新消息"),
            "clickAction": {"actionType": 0},
        }
        cat = CFG.get("pushCategory")
        if cat:
            notif["category"] = cat
        inner["notification"] = notif
    opts = {"testMessage": testmsg, "ttl": ttl}
    if ptype == "6":
        opts["backgroundMode"] = int(CFG.get("backgroundMode", 1))
    payload = make_payload(inner)
    payload["pushOptions"] = opts
    _push(ptype, payload)


def handle_message(msg: dict):
    now = time.time()
    with _lock:
        fresh = now - last_hb < FRESH_S
    title = msg.get("title") or CFG["topic"]
    body = msg.get("message", "")
    if fresh:
        log("app alive (hb fresh), skip push: id=%s" % msg.get("id"))
        return
    log("app stale, pushing: id=%s" % msg.get("id"))
    send_push(title, body)


def sse_loop():
    base = CFG["ntfyBase"].rstrip("/") + "/" + CFG["topic"]
    url = base + "/sse"
    while True:
        try:
            req = urllib.request.Request(url, headers={"Accept": "text/event-stream"})
            with urllib.request.urlopen(req, timeout=120) as r:
                log("sse connected:", url)
                for line in r:
                    line = line.decode(errors="replace").strip()
                    if not line.startswith("data:"):
                        continue
                    try:
                        msg = json.loads(line[5:].strip())
                    except ValueError:
                        continue
                    if msg.get("event") == "message":
                        handle_message(msg)
        except Exception as e:
            log("sse error:", e, "- reconnect in 5s")
            time.sleep(5)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _json(self, code, obj):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/status":
            with _lock:
                obj = {
                    "last_hb": last_hb,
                    "hb_age": round(time.time() - last_hb, 1),
                    "has_token": bool(push_token),
                    "last_push": last_push,
                    "projectId": CFG.get("projectId") or CFG.get("appId", ""),
                }
            self._json(200, obj)
        else:
            self._json(404, {"err": "not found"})

    def do_POST(self):
        global push_token, last_hb
        n = int(self.headers.get("Content-Length", 0))
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except ValueError:
            body = {}
        if self.path == "/register":
            push_token = str(body.get("token", ""))
            try:
                with open(TOKEN_FILE, "w") as f:
                    f.write(push_token)
            except OSError:
                pass
            log("token registered, len =", len(push_token))
            self._json(200, {"ok": True})
        elif self.path == "/heartbeat":
            with _lock:
                last_hb = time.time()
            self._json(200, {"ok": True})
        elif self.path == "/test":
            send_push(body.get("title", "test"), body.get("body", "hello"))
            self._json(200, {"ok": True})
        else:
            self._json(404, {"err": "not found"})


def main():
    global push_token
    if os.path.exists(TOKEN_FILE):
        try:
            push_token = open(TOKEN_FILE).read().strip()
            if push_token:
                log("restored push token from disk, len =", len(push_token))
        except OSError:
            pass
    threading.Thread(target=sse_loop, daemon=True).start()
    port = int(CFG.get("listenPort", 8190))
    srv = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    log("sidecar listening on", port, "topic:", CFG["topic"])
    srv.serve_forever()


if __name__ == "__main__":
    main()
