import { webSocket, http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { NtfySettings, SettingsStore } from '../model/Settings';
import { NtfyMessage } from '../model/NtfyMessage';
import { Notifier } from './Notifier';
import { KeepAlive } from './KeepAlive';
import { PushRegister } from '../push/PushRegister';

export enum ConnStatus {
  DISABLED = 0,
  CONNECTING = 1,
  CONNECTED = 2,
  RECONNECTING = 3,
  ERROR_AUTH = 4,
  ERROR_SERVER = 5
}

const TAG: string = 'NtfyConnection';
const DOMAIN: number = 0x0001;
const MAX_BACKOFF_MS: number = 60000;
const WATCHDOG_SILENCE_MS: number = 180000;
const POLL_INTERVAL_MS: number = 60 * 1000;

export class NtfyConnection {
  private static inst: NtfyConnection | undefined = undefined;

  static get(): NtfyConnection {
    if (!NtfyConnection.inst) {
      NtfyConnection.inst = new NtfyConnection();
    }
    return NtfyConnection.inst;
  }

  private ws: webSocket.WebSocket | undefined = undefined;
  private settings: NtfySettings = { server: '', token: '', topics: '', enabled: false };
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
  private recent: NtfyMessage[] = [];
  private ctx: common.Context | undefined = undefined;

  onStatus: (status: ConnStatus) => void = () => {
  };
  onMessage: (m: NtfyMessage) => void = () => {
  };

  async start(ctx: common.Context, s: NtfySettings): Promise<void> {
    this.ctx = ctx;
    this.settings = s;
    if (!s.enabled || s.topics.length === 0 || s.server.length === 0) {
      this.setStatus(ConnStatus.DISABLED);
      return;
    }
    if (this.running) {
      return;
    }
    this.running = true;
    this.intentional = false;
    this.backoffMs = 1000;
    const saved: number = await SettingsStore.loadLastTime(ctx);
    this.lastTime = saved > 0 ? saved : Math.floor(Date.now() / 1000);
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

  getRecent(): NtfyMessage[] {
    return this.recent;
  }

  private setStatus(s: ConnStatus): void {
    this.status = s;
    this.onStatus(s);
    KeepAlive.updateStatus(this.statusRes());
  }

  private statusRes(): Resource {
    switch (this.status) {
      case ConnStatus.CONNECTED:
        return $r('app.string.status_connected');
      case ConnStatus.CONNECTING:
        return $r('app.string.status_connecting');
      case ConnStatus.RECONNECTING:
        return $r('app.string.status_reconnecting');
      case ConnStatus.ERROR_AUTH:
        return $r('app.string.status_error_auth');
      case ConnStatus.ERROR_SERVER:
        return $r('app.string.status_error_server');
      default:
        return $r('app.string.status_disabled');
    }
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
    let base: string = this.settings.server.trim();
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
    let url: string = base + '/' + this.settings.topics.trim() + '/ws';
    if (this.lastTime > 0) {
      url += '?since=' + this.lastTime.toString();
    }
    return url;
  }

  private httpBase(): string {
    let base: string = this.settings.server.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      base = 'https://' + base;
    }
    while (base.endsWith('/')) {
      base = base.slice(0, base.length - 1);
    }
    return base;
  }

  private authHeader(): string | undefined {
    const t: string = this.settings.token.trim();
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
    if (!this.running || !this.settings.enabled) {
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
    if (!this.running || !this.settings.enabled) {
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
      PushRegister.heartbeat(this.settings.server);
    }, POLL_INTERVAL_MS);
  }

  private poll(): void {
    if (!this.running || !this.settings.enabled) {
      return;
    }
    const url: string = this.httpBase() + '/' + this.settings.topics.trim() +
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
        for (let i: number = 0; i < lines.length; i++) {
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
      hilog.warn(DOMAIN, TAG, 'poll failed: %{public}s', e.message);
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
    if (m.time > this.lastTime) {
      this.lastTime = m.time;
      if (this.ctx) {
        SettingsStore.saveLastTime(this.ctx, m.time).catch(() => {
        });
      }
    }
    this.recent.unshift(m);
    if (this.recent.length > 50) {
      this.recent = this.recent.slice(0, 50);
    }
    this.onMessage(m);
    Notifier.notify(m);
  }
}
