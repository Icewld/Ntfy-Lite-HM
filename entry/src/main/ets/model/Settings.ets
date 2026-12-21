import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

// One ntfy server the app subscribes to. Several can be active at once.
export interface NtfyServerConfig {
  id: string;
  name: string;
  server: string;
  token: string;
  topics: string;
  enabled: boolean;
  // epoch seconds of the newest message notified from this server
  lastTime: number;
}

export interface AppPrefs {
  // 'system' | 'zh' | 'en'
  language: string;
  // 'system' | 'light' | 'dark'
  theme: string;
}

export const LANG_SYSTEM: string = 'system';
export const LANG_ZH: string = 'zh';
export const LANG_EN: string = 'en';
export const THEME_SYSTEM: string = 'system';
export const THEME_LIGHT: string = 'light';
export const THEME_DARK: string = 'dark';

const PREF_NAME: string = 'ntfy_settings';
const KEY_SERVERS: string = 'servers';
const KEY_PREFS: string = 'app_prefs';
// legacy single-server keys (pre multi-server), migrated on first load
const KEY_SERVER: string = 'server';
const KEY_TOKEN: string = 'token';
const KEY_TOPICS: string = 'topics';
const KEY_ENABLED: string = 'enabled';
const KEY_LAST_TIME: string = 'last_time';

export function newId(): string {
  return util.generateRandomUUID();
}

// "https://ntfy.sh/" -> "ntfy.sh"; falls back to the raw input.
export function hostOf(server: string): string {
  const noProto: string = server.replace(/^https?:\/\//, '').replace(/^wss?:\/\//, '');
  const host: string = noProto.split('/')[0];
  return host.length > 0 ? host : server;
}

export class SettingsStore {
  private static store: preferences.Preferences | undefined = undefined;

  private static async getStore(ctx: common.Context): Promise<preferences.Preferences> {
    if (SettingsStore.store) {
      return SettingsStore.store;
    }
    SettingsStore.store = await preferences.getPreferences(ctx, PREF_NAME);
    return SettingsStore.store;
  }

  static async loadServers(ctx: common.Context): Promise<NtfyServerConfig[]> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    const raw: string = (await store.get(KEY_SERVERS, '')) as string;
    if (raw.length > 0) {
      return SettingsStore.parseList(raw);
    }
    // Migrate the legacy single-server layout once.
    const server: string = (await store.get(KEY_SERVER, '')) as string;
    const token: string = (await store.get(KEY_TOKEN, '')) as string;
    const topics: string = (await store.get(KEY_TOPICS, '')) as string;
    const enabled: boolean = (await store.get(KEY_ENABLED, false)) as boolean;
    const lastTime: number = (await store.get(KEY_LAST_TIME, 0)) as number;
    if (server.length === 0 && topics.length === 0) {
      return [];
    }
    const cfg: NtfyServerConfig = {
      id: newId(),
      name: hostOf(server),
      server: server,
      token: token,
      topics: topics,
      enabled: enabled,
      lastTime: lastTime
    };
    const list: NtfyServerConfig[] = [cfg];
    await store.put(KEY_SERVERS, JSON.stringify(list));
    await store.flush();
    return list;
  }

  static async saveServers(ctx: common.Context, list: NtfyServerConfig[]): Promise<void> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    await store.put(KEY_SERVERS, JSON.stringify(list));
    await store.flush();
  }

  static async loadPrefs(ctx: common.Context): Promise<AppPrefs> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    const raw: string = (await store.get(KEY_PREFS, '')) as string;
    const prefs: AppPrefs = { language: LANG_SYSTEM, theme: THEME_SYSTEM };
    if (raw.length > 0) {
      try {
        const obj = JSON.parse(raw) as Record<string, Object>;
        const lang = obj['language'];
        if (typeof lang === 'string') {
          prefs.language = lang;
        }
        const theme = obj['theme'];
        if (typeof theme === 'string') {
          prefs.theme = theme;
        }
      } catch (e) {
        // keep defaults
      }
    }
    return prefs;
  }

  static async savePrefs(ctx: common.Context, p: AppPrefs): Promise<void> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    await store.put(KEY_PREFS, JSON.stringify(p));
    await store.flush();
  }

  private static parseList(raw: string): NtfyServerConfig[] {
    const out: NtfyServerConfig[] = [];
    try {
      const arr = JSON.parse(raw) as Record<string, Object>[];
      for (let i = 0; i < arr.length; i++) {
        const obj = arr[i];
        const id = obj['id'];
        const server = obj['server'];
        if (typeof id !== 'string' || typeof server !== 'string') {
          continue;
        }
        const cfg: NtfyServerConfig = {
          id: id,
          name: typeof obj['name'] === 'string' ? (obj['name'] as string) : hostOf(server),
          server: server,
          token: typeof obj['token'] === 'string' ? (obj['token'] as string) : '',
          topics: typeof obj['topics'] === 'string' ? (obj['topics'] as string) : '',
          enabled: typeof obj['enabled'] === 'boolean' ? (obj['enabled'] as boolean) : false,
          lastTime: typeof obj['lastTime'] === 'number' ? (obj['lastTime'] as number) : 0
        };
        out.push(cfg);
      }
    } catch (e) {
      return [];
    }
    return out;
  }
}