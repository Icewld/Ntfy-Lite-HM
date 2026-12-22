import { webSocket, http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyMessage } from '../model/NtfyMessage';
import { NtfyServerConfig } from '../model/Settings';
import { ConnStatus } from '../model/ConnStatus';
import { Notifier } from './Notifier';
import { PushRegister } from '../push/PushRegister';

const TAG: string = 'NtfyConnection';
const DOMAIN: number = 0x0001;
const MAX_BACKOFF_MS: number = 60000;
const WATCHDOG_SILENCE_MS: number = 180000;
const POLL_INTERVAL_MS: number = 60 * 1000;

export type StatusCallback = (s: ConnStatus) => void;
export type MessageCallback = (m: NtfyMessage) => boolean;
export type PersistCallback = () => void;

// One live subscription to a single ntfy server. NtfyHub owns one instance
// per configured server; all state (reconnect backoff, watchdog, dedup) is
// per instance. The config object is shared with the hub, so updating
// cfg.lastTime here and calling onPersist persists it.
export class NtfyConnection {
  private cfg: NtfyServerConfig;
  private onStatusCb: StatusCallback;
  private onMessageCb: MessageCallback;
  private onPersistCb: PersistCallback;

  private ws: webSocket.WebSocket | undefined = undefined;
  private status: ConnStatus = ConnStatus.DISABLED;
  private running: boolean = false;
  private intentional: boolean = false;
  private backoffMs: number = 1000;
  private reconnectTimer: number = -1;
  private pollTimer: number = -1;
  private watchdogTimer: number = -1;
  private lastRxMs: number = 0;
  private lastTime: number = 0;
  private seen: Set<string> = new Set<string>();

  constructor(cfg: NtfyServerConfig, onStatus: StatusCallback, onMessage: MessageCallback,
    onPersist: PersistCallback) {
    this.cfg = cfg;
    this.onStatusCb = onStatus;
    this.onMessageCb = onMessage;
    this.onPersistCb = onPersist;
  }

  get serverId(): string {
    return this.cfg.id;
  }

  async start(): Promise<void> {
    const c: NtfyServerConfig = this.cfg;
    if (!c.enabled || c.topics.length === 0 || c.server.length === 0) {
      this.setStatus(ConnStatus.DISABLED);
      return;
    }
    if (this.running) {
      return;
    }
    this.running = true;
    this.intentional = false;
    this.backoffMs = 1000;
    this.lastTime = c.lastTime > 0 ? c.lastTime : Math.floor(Date.now() / 1000);
    this.clearTimers();
    this.connect();
    this.startPoll();
    this.startWatchdog();
  }

  stop(): void {
    this.running = false;
    this.intentional = true;
    this.clearTimers();
    if (this.ws) {
      try {
        this.ws.close();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'ws close failed: %{public}s', (e as Error).message);
      }
      this.ws = undefined;
    }
    this.setStatus(ConnStatus.DISABLED);
  }

  getStatus(): ConnStatus {
    return this.status;
  }

  private setStatus(s: ConnStatus): void {
    this.status = s;
    this.onStatusCb(s);
  }

  private clearTimers(): void {
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
    if (this.watchdogTimer >= 0) {
      clearInterval(this.watchdogTimer);
      this.watchdogTimer = -1;
    }
  }

  private startWatchdog(): void {
    if (this.watchdogTimer >= 0) {
      clearInterval(this.watchdogTimer);
    }
    this.watchdogTimer = setInterval(() => {
      if (!this.running || this.status !== ConnStatus.CONNECTED) {
        return;
      }
      const silent: number = Date.now() - this.lastRxMs;
      if (silent > WATCHDOG_SILENCE_MS) {
        hilog.warn(DOMAIN, TAG, 'ws silent %{public}d ms, force reconnect', silent);
        if (this.ws) {
          try {
            this.ws.close();
          } catch (e) {
            hilog.warn(DOMAIN, TAG, 'watchdog ws close failed: %{public}s', (e as Error).message);
          }
          this.ws = undefined;
        }
        this.scheduleReconnect();
      }
    }, 60000);
  }

  private wsUrl(): string {
    let base: string = this.cfg.server.trim();
    if (base.startsWith('http://')) {
      base = 'ws://' + base.slice(7);
    } else if (base.startsWith('https://')) {
      base = 'wss://' + base.slice(8);
    } else if (!base.startsWith('ws://') && !base.startsWith('wss://')) {
      base = 'wss://' + base;
    }
    while (base.endsWith('/')) {
      base = base.slice(0, base.length - 1);
    }
    let url: string = base + '/' + this.cfg.topics.trim() + '/ws';
    if (this.lastTime > 0) {
      url += '?since=' + this.lastTime.toString();
    }
    return url;
  }

  private httpBase(): string {
    let base: string = this.cfg.server.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      base = 'https://' + base;
    }
    while (base.endsWith('/')) {
      base = base.slice(0, base.length - 1);
    }
    return base;
  }

  private authHeader(): string | undefined {
    const t: string = this.cfg.token.trim();
    if (t.length === 0) {
      return undefined;
    }
    if (t.includes(':')) {
      const bytes: Uint8Array = new util.TextEncoder().encode(t);
      const b64: string = new util.Base64Helper().encodeToStringSync(bytes);
      return 'Basic ' + b64;
    }
    return 'Bearer ' + t;
  }

  private connect(): void {
    if (!this.running || !this.cfg.enabled) {
      return;
    }
    this.intentional = false;
    this.setStatus(this.backoffMs === 1000 ? ConnStatus.CONNECTING : ConnStatus.RECONNECTING);
    const ws: webSocket.WebSocket = webSocket.createWebSocket();
    this.ws = ws;
    const header: Record<string, string> = {};
    const auth: string | undefined = this.authHeader();
    if (auth !== undefined) {
      header['Authorization'] = auth;
    }
    const opts: webSocket.WebSocketRequestOptions = { header: header };
    ws.on('open', () => {
      this.backoffMs = 1000;
      this.lastRxMs = Date.now();
      this.setStatus(ConnStatus.CONNECTED);
    });
    ws.on('message', (err: Error, data: string | ArrayBuffer) => {
      this.lastRxMs = Date.now();
      if (typeof data === 'string') {
        this.handleRaw(data);
      }
    });
    ws.on('close', () => {
      if (this.intentional) {
        return;
      }
      this.scheduleReconnect();
    });
    ws.on('error', (err: Error) => {
      const msg: string = (err !== undefined && err.message !== undefined) ? err.message : '';
      hilog.warn(DOMAIN, TAG, 'ws error: %{public}s', msg);
      if (msg.includes('401')) {
        this.setStatus(ConnStatus.ERROR_AUTH);
      } else {
        this.setStatus(ConnStatus.ERROR_SERVER);
      }
      this.scheduleReconnect();
    });
    ws.connect(this.wsUrl(), opts).then((ok: boolean) => {
      if (!ok) {
        this.scheduleReconnect();
      }
    }).catch((e: Error) => {
      const msg: string = (e !== undefined && e.message !== undefined) ? e.message : '';
      hilog.warn(DOMAIN, TAG, 'ws connect failed: %{public}s', msg);
      if (msg.includes('401')) {
        this.setStatus(ConnStatus.ERROR_AUTH);
      } else {
        this.setStatus(ConnStatus.ERROR_SERVER);
      }
      this.scheduleReconnect();
    });
  }

  private scheduleReconnect(): void {
    if (!this.running || !this.cfg.enabled) {
      return;
    }
    if (this.reconnectTimer >= 0) {
      return;
    }
    this.setStatus(ConnStatus.RECONNECTING);
    const delay: number = this.backoffMs;
    this.backoffMs = Math.min(this.backoffMs * 2, MAX_BACKOFF_MS);
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      this.connect();
    }, delay);
  }

  private startPoll(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
    }
    this.pollTimer = setInterval(() => {
      this.poll();
      PushRegister.heartbeat(this.cfg.server);
    }, POLL_INTERVAL_MS);
  }

  private poll(): void {
    if (!this.running || !this.cfg.enabled) {
      return;
    }
    const url: string = this.httpBase() + '/' + this.cfg.topics.trim() +
      '/json?poll=1&since=' + this.lastTime.toString();
    const header: Record<string, string> = {};
    const auth: string | undefined = this.authHeader();
    if (auth !== undefined) {
      header['Authorization'] = auth;
    }
    const reqOpts: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: header,
      connectTimeout: 10000,
      readTimeout: 15000
    };
    http.createHttp().request(url, reqOpts).then((resp: http.HttpResponse) => {
      hilog.info(DOMAIN, TAG, 'poll code=%{public}d', resp.responseCode);
      if (resp.responseCode === 200) {
        const lines: string[] = (resp.result as string).split('\n');
        for (let i = 0; i < lines.length; i++) {
          const line: string = lines[i].trim();
          if (line.length === 0) {
            continue;
          }
          let obj: Record<string, Object>;
          try {
            obj = JSON.parse(line) as Record<string, Object>;
          } catch (e) {
            continue;
          }
          const event = obj['event'];
          if (typeof event === 'string' && event === 'message') {
            this.handleMessage(obj);
          }
        }
      }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'poll failed: %{public}s', (e as Error).message);
    });
  }

  private handleRaw(raw: string): void {
    let obj: Record<string, Object>;
    try {
      obj = JSON.parse(raw) as Record<string, Object>;
    } catch (e) {
      return;
    }
    const event = obj['event'];
    if (typeof event !== 'string') {
      return;
    }
    if (event === 'message') {
      this.handleMessage(obj);
    }
  }

  // Advance the since cursor to now. Called when the user clears history so a
  // reconnect does not replay old messages into the emptied list (observed on
  // device: cleared messages reappeared after app restart).
  bumpSinceNow(): void {
    this.lastTime = Math.floor(Date.now() / 1000);
    this.cfg.lastTime = this.lastTime;
    this.onPersistCb();
  }

  private handleMessage(obj: Record<string, Object>): void {
    const m: NtfyMessage = NtfyMessage.fromJson(obj);
    if (m.id.length === 0) {
      return;
    }
    if (this.seen.has(m.id)) {
      return;
    }
    this.seen.add(m.id);
    if (this.seen.size > 500) {
      const arr: string[] = Array.from(this.seen);
      this.seen = new Set<string>(arr.slice(arr.length - 250));
    }
    m.server = this.cfg.name.length > 0 ? this.cfg.name : this.cfg.server;
    if (m.time > this.lastTime) {
      this.lastTime = m.time;
      this.cfg.lastTime = m.time;
      this.onPersistCb();
    }
    // Notify only for messages that were newly stored. ntfy replays the last
    // cached message on every connect (inclusive `since`), and that replay
    // must not re-raise the previous notification.
    const added: boolean = this.onMessageCb(m);
    if (added) {
      Notifier.notify(m);
    }
  }
}
