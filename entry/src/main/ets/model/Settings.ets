import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export interface NtfySettings {
  server: string;
  token: string;
  topics: string;
  enabled: boolean;
}

const PREF_NAME: string = 'ntfy_settings';
const KEY_SERVER: string = 'server';
const KEY_TOKEN: string = 'token';
const KEY_TOPICS: string = 'topics';
const KEY_ENABLED: string = 'enabled';
const KEY_LAST_TIME: string = 'last_time';

export class SettingsStore {
  private static store: preferences.Preferences | undefined = undefined;

  private static async getStore(ctx: common.Context): Promise<preferences.Preferences> {
    if (SettingsStore.store) {
      return SettingsStore.store;
    }
    SettingsStore.store = await preferences.getPreferences(ctx, PREF_NAME);
    return SettingsStore.store;
  }

  static async load(ctx: common.Context): Promise<NtfySettings> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    const s: NtfySettings = {
      server: (await store.get(KEY_SERVER, '')) as string,
      token: (await store.get(KEY_TOKEN, '')) as string,
      topics: (await store.get(KEY_TOPICS, '')) as string,
      enabled: (await store.get(KEY_ENABLED, false)) as boolean
    };
    return s;
  }

  static async save(ctx: common.Context, s: NtfySettings): Promise<void> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    await store.put(KEY_SERVER, s.server);
    await store.put(KEY_TOKEN, s.token);
    await store.put(KEY_TOPICS, s.topics);
    await store.put(KEY_ENABLED, s.enabled);
    await store.flush();
  }

  static async loadLastTime(ctx: common.Context): Promise<number> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    return (await store.get(KEY_LAST_TIME, 0)) as number;
  }

  static async saveLastTime(ctx: common.Context, t: number): Promise<void> {
    const store: preferences.Preferences = await SettingsStore.getStore(ctx);
    await store.put(KEY_LAST_TIME, t);
    await store.flush();
  }
}