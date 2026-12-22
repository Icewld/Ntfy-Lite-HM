import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsStore, NtfyServerConfig } from '../model/Settings';
import { MessageStore } from '../model/MessageStore';
import { NtfyMessage } from '../model/NtfyMessage';
import { ConnStatus } from '../model/ConnStatus';
import { NtfyConnection } from './NtfyConnection';
import { KeepAlive } from './KeepAlive';
import { PushRegister } from '../push/PushRegister';

const TAG: string = 'NtfyHub';
const DOMAIN: number = 0x0001;

// Owns every per-server NtfyConnection, aggregates their statuses for the
// persistent notification and the UI, and routes received messages into the
// MessageStore. Also the single place that persists server configuration.
export class NtfyHub {
  private static inst: NtfyHub | undefined = undefined;

  static get(): NtfyHub {
    if (!NtfyHub.inst) {
      NtfyHub.inst = new NtfyHub();
    }
    return NtfyHub.inst;
  }

  private ctx: common.Context | undefined = undefined;
  private servers: NtfyServerConfig[] = [];
  private conns: Map<string, NtfyConnection> = new Map();
  private statuses: Map<string, ConnStatus> = new Map();
  // UI hooks: aggregate status changed / a server's status changed.
  onAggregate: (s: ConnStatus) => void = () => {
  };
  onServerStatus: (id: string, s: ConnStatus) => void = () => {
  };

  getServers(): NtfyServerConfig[] {
    return this.servers;
  }

  getStatus(id: string): ConnStatus {
    const s: ConnStatus | undefined = this.statuses.get(id);
    return s !== undefined ? s : ConnStatus.DISABLED;
  }

  // Aggregate status across all enabled servers for the persistent
  // notification and the status footer.
  aggregate(): ConnStatus {
    const list: NtfyServerConfig[] = this.servers.filter((c: NtfyServerConfig): boolean => {
      return c.enabled && c.server.length > 0 && c.topics.length > 0;
    });
    if (list.length === 0) {
      return ConnStatus.DISABLED;
    }
    let sawConnecting: boolean = false;
    let sawReconnecting: boolean = false;
    let sawAuth: boolean = false;
    let sawServer: boolean = false;
    for (let i = 0; i < list.length; i++) {
      const st: ConnStatus = this.getStatus(list[i].id);
      if (st === ConnStatus.CONNECTED) {
        return ConnStatus.CONNECTED;
      }
      if (st === ConnStatus.CONNECTING) {
        sawConnecting = true;
      } else if (st === ConnStatus.RECONNECTING) {
        sawReconnecting = true;
      } else if (st === ConnStatus.ERROR_AUTH) {
        sawAuth = true;
      } else if (st === ConnStatus.ERROR_SERVER) {
        sawServer = true;
      }
    }
    if (sawConnecting) {
      return ConnStatus.CONNECTING;
    }
    if (sawReconnecting) {
      return ConnStatus.RECONNECTING;
    }
    if (sawAuth) {
      return ConnStatus.ERROR_AUTH;
    }
    if (sawServer) {
      return ConnStatus.ERROR_SERVER;
    }
    return ConnStatus.CONNECTING;
  }

  private refresh(): void {
    const agg: ConnStatus = this.aggregate();
    this.onAggregate(agg);
    KeepAlive.updateStatus(agg);
  }

  private persist(): void {
    const ctx: common.Context | undefined = this.ctx;
    if (!ctx) {
      return;
    }
    SettingsStore.saveServers(ctx, this.servers).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'save servers failed: %{public}s', e.message);
    });
  }

  async init(ctx: common.Context): Promise<void> {
    this.ctx = ctx;
    await MessageStore.load(ctx);
    this.servers = await SettingsStore.loadServers(ctx);
    this.startAll();
    PushRegister.registerAll(this.servers);
  }

  private startAll(): void {
    this.stopAll();
    for (let i = 0; i < this.servers.length; i++) {
      const cfg: NtfyServerConfig = this.servers[i];
      if (!cfg.enabled || cfg.server.length === 0 || cfg.topics.length === 0) {
        this.statuses.set(cfg.id, ConnStatus.DISABLED);
        continue;
      }
      const conn: NtfyConnection = new NtfyConnection(cfg,
        (s: ConnStatus) => {
          this.statuses.set(cfg.id, s);
          this.onServerStatus(cfg.id, s);
          this.refresh();
        },
        (m: NtfyMessage): boolean => {
          return MessageStore.add(m);
        },
        () => {
          this.persist();
        });
      this.conns.set(cfg.id, conn);
      conn.start().catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'conn start failed: %{public}s', e.message);
      });
    }
    const anyEnabled: boolean = this.servers.some((c: NtfyServerConfig): boolean => {
      return c.enabled && c.server.length > 0 && c.topics.length > 0;
    });
    if (anyEnabled && this.ctx) {
      KeepAlive.start(this.ctx).catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'KeepAlive start failed: %{public}s', e.message);
      });
    } else if (this.ctx) {
      KeepAlive.stop(this.ctx).catch(() => {
      });
    }
    this.refresh();
  }

  private stopAll(): void {
    this.conns.forEach((conn: NtfyConnection) => {
      conn.stop();
    });
    this.conns.clear();
  }

  stopAllPublic(): void {
    this.stopAll();
  }

  // Advance every live connection's since cursor to now; used after clearing
  // the message history so old messages are not replayed on reconnect.
  bumpSinceAll(): void {
    this.conns.forEach((conn: NtfyConnection) => {
      conn.bumpSinceNow();
    });
  }

  async addServer(ctx: common.Context, cfg: NtfyServerConfig): Promise<void> {
    this.ctx = ctx;
    this.servers.push(cfg);
    this.persist();
    this.startAll();
  }

  async updateServer(ctx: common.Context, id: string, next: NtfyServerConfig): Promise<void> {
    this.ctx = ctx;
    this.servers = this.servers.map((c: NtfyServerConfig): NtfyServerConfig => {
      if (c.id !== id) {
        return c;
      }
      const merged: NtfyServerConfig = {
        id: c.id,
        name: next.name,
        server: next.server,
        token: next.token,
        topics: next.topics,
        enabled: next.enabled,
        lastTime: c.lastTime
      };
      return merged;
    });
    this.persist();
    this.startAll();
  }

  async removeServer(ctx: common.Context, id: string): Promise<void> {
    this.ctx = ctx;
    this.servers = this.servers.filter((c: NtfyServerConfig): boolean => c.id !== id);
    this.persist();
    this.startAll();
  }

  async setEnabled(ctx: common.Context, id: string, enabled: boolean): Promise<void> {
    this.ctx = ctx;
    this.servers = this.servers.map((c: NtfyServerConfig): NtfyServerConfig => {
      if (c.id === id) {
        const merged: NtfyServerConfig = {
          id: c.id,
          name: c.name,
          server: c.server,
          token: c.token,
          topics: c.topics,
          enabled: enabled,
          lastTime: c.lastTime
        };
        return merged;
      }
      return c;
    });
    this.persist();
    this.startAll();
  }
}
