import { UIAbility, common } from '@kit.AbilityKit';
import { pushService, pushCommon } from '@kit.PushKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { decryptPushMsg, PushMsg } from './PushCrypto';

const TAG: string = 'PushBackground';
const DOMAIN: number = 0x0001;
const NOTIFY_ID: number = 1001;
// Probe: which PushType bucket does a push-type 6 message land in?
const PROBE_TYPES: pushService.PushType[] = ['BACKGROUND', 'DEFAULT', 'IM', 'VoIP'];

interface BackgroundData {
  extraData?: string;
  data?: string;
}

let registered: boolean = false;

function deliver(context: common.UIAbilityContext, data: pushCommon.PushPayload, routed: string): void {
  const raw: string = data.data ?? '';
  hilog.info(DOMAIN, TAG, 'message routed=%{public}s type=%{public}s dataLen=%{public}d raw=%{public}s',
    routed, data.type, raw.length, raw.substring(0, 120));
  if (raw.length === 0) {
    return;
  }
  // Delivery wraps our ciphertext twice: Push Kit hands over
  // {"data": "<b64>", "header": {...}} and the sidecar put the b64 under
  // payload.extraData. Unwrap whichever wrapper is present; fall back to
  // the raw string (already-b64) path.
  let extra: string = raw;
  if (raw.startsWith('{')) {
    try {
      const wrapped: BackgroundData = JSON.parse(raw) as BackgroundData;
      if (wrapped.data !== undefined) {
        extra = wrapped.data;
      } else if (wrapped.extraData !== undefined) {
        extra = wrapped.extraData;
      }
    } catch (e) {
      // keep raw
    }
  }
  decryptPushMsg(extra).then((msg: PushMsg) => {
    const request: notificationManager.NotificationRequest = {
      id: NOTIFY_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: msg.title ?? 'NtfyLite',
          text: msg.body ?? ''
        }
      }
    };
    notificationManager.publish(request).then(() => {
      hilog.info(DOMAIN, TAG, 'local notification published, title=%{public}s', msg.title ?? '');
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'publish failed: %{public}s', e.message);
    });
  }).catch((e: Error) => {
    hilog.warn(DOMAIN, TAG, 'decrypt failed: %{public}s', e.message);
  });
}

// Push Kit background (push-type 6) messages are cached on the device when
// the app is not in the foreground and delivered via these callbacks once the
// app starts. We decrypt the sidecar ciphertext and raise a local
// notification, so the message content never travels in the clear.
export class PushBackground {
  static register(ability: UIAbility): void {
    if (registered) {
      return;
    }
    registered = true;
    const context = ability.context;
    for (let i = 0; i < PROBE_TYPES.length; i++) {
      const t: pushService.PushType = PROBE_TYPES[i];
      try {
        pushService.receiveMessage(t, ability, (data: pushCommon.PushPayload) => {
          deliver(context, data, t);
        });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'receiveMessage(%{public}s) failed: %{public}s',
          t, (e as Error).message);
      }
    }
    hilog.info(DOMAIN, TAG, 'receiveMessage registered');
  }
}