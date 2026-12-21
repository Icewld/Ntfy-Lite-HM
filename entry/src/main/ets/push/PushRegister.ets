import { pushService } from '@kit.PushKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { SettingsStore, NtfySettings } from '../model/Settings';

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
  static async register(context: common.Context): Promise<void> {
    try {
      const s: NtfySettings = await SettingsStore.load(context);
      if (!s.enabled || s.topics.length === 0 || s.server.length === 0) {
        return;
      }
      const token: string = await pushService.getToken();
      const body: RegisterBody = { token: token };
      const code: number = await postJson(sidecarBase(s.server) + '/register',
        JSON.stringify(body));
      hilog.info(DOMAIN, TAG, 'register http=%{public}d tokenLen=%{public}d', code, token.length);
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