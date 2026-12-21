import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyMessage } from './NtfyMessage';

const TAG: string = 'MessageStore';
const DOMAIN: number = 0x0001;
const MAX_MESSAGES: number = 1000;
const FILE_NAME: string = 'ntfy_messages.json';

// Persistent message history. New messages arrive newest-first from the
// connections; the list is capped and stored as JSON in the app sandbox so
// previously received messages survive restarts and can be deleted.
export class MessageStore {
  private static msgs: NtfyMessage[] = [];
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
      const arr = JSON.parse(text) as Record<string, Object>[];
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

  static add(m: NtfyMessage): void {
    for (let i = 0; i < MessageStore.msgs.length; i++) {
      const x: NtfyMessage = MessageStore.msgs[i];
      if (x.server === m.server && x.id === m.id) {
        return;
      }
    }
    MessageStore.msgs.unshift(m);
    if (MessageStore.msgs.length > MAX_MESSAGES) {
      MessageStore.msgs = MessageStore.msgs.slice(0, MAX_MESSAGES);
    }
    MessageStore.notify();
    MessageStore.persist();
  }

  static remove(m: NtfyMessage): void {
    MessageStore.msgs = MessageStore.msgs.filter((x: NtfyMessage): boolean => {
      return !(x.server === m.server && x.id === m.id);
    });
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
      const text: string = JSON.stringify(records);
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, text);
      fileIo.closeSync(file);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'persist failed: %{public}s', (e as Error).message);
    }
  }
}