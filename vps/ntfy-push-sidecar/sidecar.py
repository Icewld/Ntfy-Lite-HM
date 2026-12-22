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
its ntfy WebSocket connection, so the push is skipped (dedup).  [pre-1.2.0;
since 1.2.0 the app has no WebSocket: every message goes to EVERY registered
token as a type-0 generic doorbell and each device catches content up over
HTTP /json when the app wakes. /heartbeat is kept as a no-op for older
clients; tokens live in a list (tokens.json) with TTL/invalid pruning.]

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

TOKENS_FILE = os.path.join(HERE, "tokens.json")      # persist push tokens across restarts
LEGACY_TOKEN_FILE = os.path.join(HERE, "token.txt")  # single-token slot, pre-1.2.0
TOKEN_TTL_S = 30 * 24 * 3600          # drop tokens not re-registered for this long
INVALID_TOKEN_CODES = {"80300007", "80300008"}       # Huawei invalid/expired token
TOKEN_URL = "https://oauth-login.cloud.huawei.com/oauth2/v3/token"
PUSH_URL = "https://push-api.cloud.huawei.com/v3/{}/messages:send"

_lock = threading.Lock()
last_hb = 0.0
tokens: list = []      # [{"token": str, "last_seen": float}]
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
        return resp
    except Exception as e:
        detail = e.read().decode() if hasattr(e, "read") else str(e)
        log("push[%s] failed:" % ptype, detail[:300])
        return None


def _save_tokens():
    with _lock:
        snap = list(tokens)
    try:
        with open(TOKENS_FILE, "w") as f:
            json.dump(snap, f)
    except OSError as e:
        log("save tokens failed:", e)


def _prune_tokens(reason: str, drop: set):
    global tokens
    with _lock:
        before = len(tokens)
        tokens = [t for t in tokens if t["token"] not in drop]
        after = len(tokens)
    if before != after:
        log("pruned %d token(s) (%s), %d left" % (before - after, reason, after))
    _save_tokens()


def _sweep_tokens():
    now = time.time()
    with _lock:
        drop = {t["token"] for t in tokens if now - t.get("last_seen", 0) > TOKEN_TTL_S}
    if drop:
        _prune_tokens("ttl", drop)


def _sweep_loop():
    while True:
        time.sleep(6 * 3600)
        _sweep_tokens()


def _check_token(tok: str, resp):
    """Drop the token when Huawei says it is invalid/expired."""
    if resp is None:
        return
    try:
        obj = json.loads(resp)
    except ValueError:
        return
    code = str(obj.get("code", ""))
    msg = str(obj.get("msg", "")).lower()
    if code != "80000000" and (code in INVALID_TOKEN_CODES or "token" in msg):
        _prune_tokens("invalid", {tok})


def send_push(title: str, body: str):
    with _lock:
        snap = list(tokens)
    if not snap:
        log("push skipped: no token registered yet")
        return
    project_id = CFG.get("projectId") or CFG.get("appId") or ""
    if not project_id or not os.path.exists(CFG["saPath"]):
        log("push skipped: projectId/service account not configured yet")
        return
    ptype = str(CFG.get("pushType", "2"))
    testmsg = bool(CFG.get("testMessage", True))
    ttl = int(CFG.get("pushTtl", 86400))

    def make_payload(inner: dict, tok: str) -> dict:
        return {"payload": inner, "target": {"token": [tok]}}

    if ptype == "dual":
        # Doorbell: type-0 notification with fixed generic text -- the
        # system renders it even when the app is frozen/killed. The full
        # message list is fetched by the app over HTTP when it wakes,
        # so no type-6 payload is needed anymore.
        bell = {
            "title": CFG.get("bellTitle", "NtfyLite"),
            "body": CFG.get("bellBody", "ntfy 有新通知"),
            "clickAction": {"actionType": 0},
        }
        cat = CFG.get("pushCategory")
        if cat:
            bell["category"] = cat
        for t in snap:
            p0 = make_payload({"notification": bell}, t["token"])
            p0["pushOptions"] = {"testMessage": testmsg, "ttl": ttl}
            _check_token(t["token"], _push("0", p0))
        return

    # single-type probing routes (0 / 2 / 6)
    ct = encrypt(json.dumps({"title": title, "body": body}, ensure_ascii=False))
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
    for t in snap:
        payload = make_payload(inner, t["token"])
        payload["pushOptions"] = opts
        _check_token(t["token"], _push(ptype, payload))


def handle_message(msg: dict):
    title = msg.get("title") or CFG["topic"]
    body = msg.get("message", "")
    log("pushing doorbell to all tokens: id=%s" % msg.get("id"))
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
                    "token_count": len(tokens),
                    "last_push": last_push,
                    "projectId": CFG.get("projectId") or CFG.get("appId", ""),
                }
            self._json(200, obj)
        else:
            self._json(404, {"err": "not found"})

    def do_POST(self):
        global last_hb
        n = int(self.headers.get("Content-Length", 0))
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except ValueError:
            body = {}
        if self.path == "/register":
            tok = str(body.get("token", ""))
            if tok:
                with _lock:
                    for t in tokens:
                        if t["token"] == tok:
                            t["last_seen"] = time.time()
                            break
                    else:
                        tokens.append({"token": tok, "last_seen": time.time()})
                _save_tokens()
                log("token registered, total =", len(tokens))
            self._json(200, {"ok": True})
        elif self.path == "/heartbeat":
            # legacy clients still ping this; no longer used for decisions
            with _lock:
                last_hb = time.time()
            self._json(200, {"ok": True})
        elif self.path == "/test":
            send_push(body.get("title", "test"), body.get("body", "hello"))
            self._json(200, {"ok": True})
        else:
            self._json(404, {"err": "not found"})


def main():
    global tokens
    if os.path.exists(TOKENS_FILE):
        try:
            with open(TOKENS_FILE) as f:
                data = json.load(f)
            if isinstance(data, list):
                tokens = [t for t in data if isinstance(t, dict) and t.get("token")]
                log("restored %d push token(s) from disk" % len(tokens))
        except (OSError, ValueError):
            pass
    elif os.path.exists(LEGACY_TOKEN_FILE):
        try:
            tok = open(LEGACY_TOKEN_FILE).read().strip()
            if tok:
                tokens = [{"token": tok, "last_seen": time.time()}]
                log("migrated legacy single token, len =", len(tok))
                _save_tokens()
        except OSError:
            pass
    _sweep_tokens()
    threading.Thread(target=_sweep_loop, daemon=True).start()
    threading.Thread(target=sse_loop, daemon=True).start()
    port = int(CFG.get("listenPort", 8190))
    srv = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    log("sidecar listening on", port, "topic:", CFG["topic"])
    srv.serve_forever()


if __name__ == "__main__":
    main()
