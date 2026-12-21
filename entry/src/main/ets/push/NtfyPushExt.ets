import { pushCommon, RemoteNotificationExtensionAbility } from '@kit.PushKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { decryptPushMsg, PushMsg } from './PushCrypto';

const TAG: string = 'NtfyPushExt';
const DOMAIN: number = 0x0001;

// Runs in the Push Kit notification-extension process: the system wakes it
// even when the app is frozen or killed, we decrypt, and the system renders
// the returned title/text as the notification. Returning an empty object
// falls back to the original (placeholder) content the server sent.
// Used when push-type 2 (extension message) is enabled; today the sidecar
// sends push-type 6 and PushBackground raises the local notification.
export default class NtfyPushExt extends RemoteNotificationExtensionAbility {
  async onReceiveMessage(info: pushCommon.RemoteNotificationInfo): Promise<pushCommon.RemoteNotificationContent> {
    const data: string = info.data ?? '';
    hilog.info(DOMAIN, TAG, 'receive type=%{public}s id=%{public}d dataLen=%{public}d',
      info.type, info.id, data.length);
    if (data.length === 0) {
      hilog.warn(DOMAIN, TAG, 'empty data field, cannot decrypt');
      return {};
    }
    try {
      const msg: PushMsg = await decryptPushMsg(data);
      hilog.info(DOMAIN, TAG, 'decrypted ok, title=%{public}s', msg.title ?? '');
      const content: pushCommon.RemoteNotificationContent = {
        title: msg.title ?? 'NtfyLite',
        text: msg.body ?? ''
      };
      return content;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'decrypt failed: %{public}s, system shows original content',
        (e as Error).message);
      return {};
    }
  }
}