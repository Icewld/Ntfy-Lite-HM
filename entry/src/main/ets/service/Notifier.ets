import { notificationManager } from '@kit.NotificationKit';
import notification from '@ohos.notification';
import { wantAgent } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyMessage } from '../model/NtfyMessage';

const TAG: string = 'Notifier';
const DOMAIN: number = 0x0001;

export class Notifier {
  private static seen: Set<string> = new Set<string>();

  static notify(m: NtfyMessage): void {
    if (Notifier.seen.has(m.id)) {
      return;
    }
    Notifier.seen.add(m.id);
    if (Notifier.seen.size > 500) {
      const arr: string[] = Array.from(Notifier.seen);
      Notifier.seen = new Set<string>(arr.slice(arr.length - 250));
    }
    const title: string = m.title.length > 0 ? m.title : m.topic;
    const req: notificationManager.NotificationRequest = {
      id: Notifier.hashId(m.id),
      slotType: Notifier.slotFor(m.priority),
      content: {
        contentType: notification.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: title,
          text: m.message
        }
      }
    };
    if (m.click.length > 0) {
      Notifier.attachClick(req, m.click);
    } else {
      Notifier.publish(req);
    }
  }

  private static async attachClick(req: notificationManager.NotificationRequest, url: string): Promise<void> {
    const wantInfo: wantAgent.WantAgentInfo = {
      wants: [{
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0
    };
    try {
      const wa = await wantAgent.getWantAgent(wantInfo);
      req.wantAgent = wa;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'getWantAgent failed: %{public}s', (e as Error).message);
    }
    Notifier.publish(req);
  }

  private static publish(req: notificationManager.NotificationRequest): void {
    notificationManager.publish(req).then(() => {
      hilog.info(DOMAIN, TAG, 'publish ok id=%{public}d', req.id);
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'publish failed: %{public}s', e.message);
    });
  }

  private static slotFor(priority: number): notification.SlotType {
    if (priority >= 5) {
      return notification.SlotType.SOCIAL_COMMUNICATION;
    }
    if (priority >= 3) {
      return notification.SlotType.SERVICE_INFORMATION;
    }
    return notification.SlotType.CONTENT_INFORMATION;
  }

  private static hashId(s: string): number {
    let h: number = 0;
    for (let i: number = 0; i < s.length; i++) {
      h = (h * 31 + s.charCodeAt(i)) | 0;
    }
    const v: number = Math.abs(h) % 1000000;
    return v === 0 ? 1 : v;
  }
}
