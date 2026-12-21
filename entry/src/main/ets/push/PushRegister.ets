import { pushService } from '@kit.PushKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { NtfyServerConfig } from '../model/Settings';

const TAG: string = 'PushRegister';
const DOMAIN: number = 0x0001;
const SIDECAR_PORT: number = 8190;

interface RegisterBody {
  token: string;
}

// Registers the Push Kit token with the VPS sidecar and keeps its
// app-alive heartbeat fresh so the sidecar knows when to skip the Huawei
// push (a live app already gets the message over the ntfy WebSocket).
export class PushRegister {
  // Registers the Push Kit token with every enabled server's sidecar
  // (deduplicated by host), so a doorbell push arrives no matter which
  // ntfy server the message came from.
  static async registerAll(servers: NtfyServerConfig[]): Promise<void> {
    try {
      const token: string = await pushService.getToken();
      const body: RegisterBody = { token: token };
      const done: Set<string> = new Set<string>();
      for (let i = 0; i < servers.length; i++) {
        const c: NtfyServerConfig = servers[i];
        if (!c.enabled || c.server.length === 0) {
          continue;
        }
        const base: string = sidecarBase(c.server);
        if (done.has(base)) {
          continue;
        }
        done.add(base);
        const code: number = await postJson(base + '/register', JSON.stringify(body));
        hilog.info(DOMAIN, TAG, 'register %{public}s http=%{public}d tokenLen=%{public}d',
          base, code, token.length);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'register failed: %{public}s', (e as Error).message);
    }
  }

  // Fire-and-forget; called from the connection poll timer (60s).
  static heartbeat(server: string): void {
    if (server.length === 0) {
      return;
    }
    postJson(sidecarBase(server) + '/heartbeat', '{}').catch(() => {
    });
  }
}

function sidecarBase(server: string): string {
  const noProto: string = server.replace(/^https?:\/\//, '');
  const host: string = noProto.split('/')[0].split(':')[0];
  return 'http://' + host + ':' + SIDECAR_PORT;
}

function postJson(url: string, extraData: string): Promise<number> {
  return new Promise((resolve: (code: number) => void) => {
    const req: http.HttpRequest = http.createHttp();
    req.request(url, {
      method: http.RequestMethod.POST,
      header: { 'Content-Type': 'application/json' },
      extraData: extraData,
      connectTimeout: 5000,
      readTimeout: 5000
    }).then((r: http.HttpResponse) => {
      req.destroy();
      resolve(r.responseCode);
    }).catch(() => {
      req.destroy();
      resolve(0);
    });
  });
}
