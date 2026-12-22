import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyMessage } from '../model/NtfyMessage';
import { NtfyServerConfig } from '../model/Settings';
import { ConnStatus } from '../model/ConnStatus';
import { Notifier } from './Notifier';

const TAG: string = 'NtfyConnection';
const DOMAIN: number = 0x0001;
const POLL_INTERVAL_MS: number = 60 * 1000;

export type StatusCallback = (s: ConnStatus) => void;
export type MessageCallback = (m: NtfyMessage) => boolean;
export type PersistCallback = () => void;

// One poll-only subscription to a single ntfy server. There is no WebSocket:
// real-time delivery is the Huawei doorbell push sent by the VPS sidecar, and
// this class catches up over HTTP /json (since-cursor + id dedup) on start, on
// foreground resume (NtfyHub.pollAll) and every POLL_INTERVAL_MS while the
// process happens to be alive. All state is per instance; the config object is
// shared with the hub, so updating cfg.lastTime here and calling onPersist
// persists it.
export class NtfyConnection {
  private cfg: NtfyServerConfig;
  private onStatusCb: StatusCallback;
  private onMessageCb: MessageCallback;
  private onPersistCb: PersistCallback;

  private status: ConnStatus = ConnStatus.DISABLED;
  private running: boolean = false;
  private pollTimer: number = -1;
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
    this.lastTime = c.lastTime > 0 ? c.lastTime : Math.floor(Date.now() / 1000);
    this.clearTimers();
    this.setStatus(ConnStatus.CONNECTING);
    this.poll();
    this.startPoll();
  }

  stop(): void {
    this.running = false;
    this.clearTimers();
    this.setStatus(ConnStatus.DISABLED);
  }

  getStatus(): ConnStatus {
    return this.status;
  }

  // Public entry for foreground refresh (EntryAbility.onForeground).
  pollOnce(): void {
    this.poll();
  }

  private setStatus(s: ConnStatus): void {
    this.status = s;
    this.onStatusCb(s);
  }

  private clearTimers(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private startPoll(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
    }
    this.pollTimer = setInterval(() => {
      this.poll();
    }, POLL_INTERVAL_MS);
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
        this.setStatus(ConnStatus.CONNECTED);
      } else if (resp.responseCode === 401) {
        this.setStatus(ConnStatus.ERROR_AUTH);
      } else {
        this.setStatus(ConnStatus.ERROR_SERVER);
      }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'poll failed: %{public}s', (e as Error).message);
      this.setStatus(ConnStatus.ERROR_SERVER);
    });
  }

  // Advance the since cursor to now. Called when the user clears history so a
  // later poll does not replay old messages into the emptied list (observed on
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
    // cached message on every poll (inclusive `since`), and that replay must
    // not re-raise the previous notification.
    const added: boolean = this.onMessageCb(m);
    if (added) {
      Notifier.notify(m);
    }
  }
}