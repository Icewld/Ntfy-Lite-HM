import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyMessage } from './NtfyMessage';

const TAG: string = 'MessageStore';
const DOMAIN: number = 0x0001;
const MAX_MESSAGES: number = 1000;
const MAX_TOMBSTONES: number = 500;
const FILE_NAME: string = 'ntfy_messages.json';

// Persistent message history. New messages arrive newest-first from the
// connections; the list is capped and stored as JSON in the app sandbox so
// previously received messages survive restarts and can be deleted.
export class MessageStore {
  private static msgs: NtfyMessage[] = [];
  // Tombstones of deleted message keys ("server|id"). ntfy replays cached
  // messages (its `since` filter is inclusive), so without tombstones a
  // deleted message would resurrect on the next launch/reconnect.
  private static deleted: string[] = [];
  private static ctx: common.Context | undefined = undefined;
  private static loaded: boolean = false;

  // Single listener slot: the UI page replaces it on every onPageShow.
  static onListChange: (() => void) | undefined = undefined;

  static all(): NtfyMessage[] {
    return MessageStore.msgs;
  }

  static async load(ctx: common.Context): Promise<void> {
    MessageStore.ctx = ctx;
    if (MessageStore.loaded) {
      return;
    }
    MessageStore.loaded = true;
    try {
      const path: string = ctx.filesDir + '/' + FILE_NAME;
      if (!fileIo.accessSync(path)) {
        return;
      }
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(path);
      const buf: ArrayBuffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buf);
      fileIo.closeSync(file);
      const text: string = new util.TextDecoder('utf-8').decodeToString(new Uint8Array(buf));
      // New format: {"msgs":[...],"deleted":[...]}. Legacy format: a bare
      // array of message records; keep reading it so upgrades don't lose
      // history.
      const parsed: Object | null = JSON.parse(text);
      let arr: Record<string, Object>[] = [];
      let del: string[] = [];
      if (Array.isArray(parsed)) {
        arr = parsed as Record<string, Object>[];
      } else if (parsed !== null && parsed !== undefined) {
        const obj: Record<string, Object> = parsed as Record<string, Object>;
        const m: Object | undefined = obj['msgs'];
        if (m !== undefined && Array.isArray(m)) {
          arr = m as Record<string, Object>[];
        }
        const d: Object | undefined = obj['deleted'];
        if (d !== undefined && Array.isArray(d)) {
          del = d as string[];
        }
      }
      MessageStore.deleted = del;
      for (let i = 0; i < arr.length && MessageStore.msgs.length < MAX_MESSAGES; i++) {
        const m: NtfyMessage | undefined = NtfyMessage.fromRecord(arr[i]);
        if (m !== undefined) {
          MessageStore.msgs.push(m);
        }
      }
      hilog.info(DOMAIN, TAG, 'loaded %{public}d messages', MessageStore.msgs.length);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'load failed: %{public}s', (e as Error).message);
    }
  }

  // Returns true only when the message is newly stored. Connections use this
  // to decide whether to raise a notification: ntfy replays the last cached
  // message on every (re)connect because its `since` filter is inclusive,
  // and that replay must not re-notify.
  static add(m: NtfyMessage): boolean {
    const k: string = MessageStore.key(m);
    if (MessageStore.deleted.includes(k)) {
      return false;
    }
    for (let i = 0; i < MessageStore.msgs.length; i++) {
      const x: NtfyMessage = MessageStore.msgs[i];
      if (x.server === m.server && x.id === m.id) {
        return false;
      }
    }
    MessageStore.msgs.unshift(m);
    if (MessageStore.msgs.length > MAX_MESSAGES) {
      MessageStore.msgs = MessageStore.msgs.slice(0, MAX_MESSAGES);
    }
    MessageStore.notify();
    MessageStore.persist();
    return true;
  }

  static remove(m: NtfyMessage): void {
    MessageStore.msgs = MessageStore.msgs.filter((x: NtfyMessage): boolean => {
      return !(x.server === m.server && x.id === m.id);
    });
    const k: string = MessageStore.key(m);
    if (!MessageStore.deleted.includes(k)) {
      MessageStore.deleted.push(k);
      if (MessageStore.deleted.length > MAX_TOMBSTONES) {
        MessageStore.deleted =
          MessageStore.deleted.slice(MessageStore.deleted.length - MAX_TOMBSTONES);
      }
    }
    MessageStore.notify();
    MessageStore.persist();
  }

  static clear(): void {
    MessageStore.msgs = [];
    MessageStore.notify();
    MessageStore.persist();
  }

  private static notify(): void {
    if (MessageStore.onListChange !== undefined) {
      MessageStore.onListChange();
    }
  }

  private static key(m: NtfyMessage): string {
    return m.server + '|' + m.id;
  }

  private static persist(): void {
    const ctx: common.Context | undefined = MessageStore.ctx;
    if (!ctx) {
      return;
    }
    try {
      const path: string = ctx.filesDir + '/' + FILE_NAME;
      const records: Record<string, string | number>[] = [];
      for (let i = 0; i < MessageStore.msgs.length; i++) {
        records.push(MessageStore.msgs[i].toRecord());
      }
      const payload: Record<string, Object> = {
        'msgs': records,
        'deleted': MessageStore.deleted
      };
      const text: string = JSON.stringify(payload);
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, text);
      fileIo.closeSync(file);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'persist failed: %{public}s', (e as Error).message);
    }
  }
}
