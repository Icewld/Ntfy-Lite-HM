import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import notification from '@ohos.notification';
import { wantAgent, common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'KeepAlive';
const DOMAIN: number = 0x0001;
const UPDATE_INTERVAL_MS: number = 5 * 60 * 1000;
const BUNDLE_NAME: string = 'com.ning.ntfylite';

export class KeepAlive {
  private static running: boolean = false;
  private static notifId: number = -1;
  private static timer: number = -1;
  private static ctx: common.Context | undefined = undefined;
  private static statusRes: Resource = $r('app.string.keepalive_title');

  static async start(ctx: common.Context): Promise<void> {
    if (KeepAlive.running) {
      return;
    }
    KeepAlive.ctx = ctx;
    const wantInfo: wantAgent.WantAgentInfo = {
      wants: [{ bundleName: BUNDLE_NAME, abilityName: 'EntryAbility' }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0
    };
    const wa = await wantAgent.getWantAgent(wantInfo);
    const res = await backgroundTaskManager.startBackgroundRunning(ctx, ['dataTransfer'], wa);
    KeepAlive.notifId = res.notificationId;
    KeepAlive.running = true;
    KeepAlive.publish();
    KeepAlive.timer = setInterval(() => {
      KeepAlive.publish();
    }, UPDATE_INTERVAL_MS);
    hilog.info(DOMAIN, TAG, 'background running started, notificationId=%{public}d', KeepAlive.notifId);
  }

  static updateStatus(res: Resource): void {
    KeepAlive.statusRes = res;
    if (KeepAlive.running) {
      KeepAlive.publish();
    }
  }

  private static publish(): void {
    if (KeepAlive.notifId < 0 || !KeepAlive.ctx) {
      return;
    }
    let text: string = 'NtfyLite';
    try {
      text = KeepAlive.ctx.resourceManager.getStringSync(KeepAlive.statusRes);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'getStringSync failed: %{public}s', (e as Error).message);
    }
    const req: notificationManager.NotificationRequest = {
      id: KeepAlive.notifId,
      content: {
        contentType: notification.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: 'NtfyLite',
          text: text
        }
      }
    };
    notificationManager.publish(req).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'keepalive publish failed: %{public}s', e.message);
    });
  }

  static async stop(ctx: common.Context): Promise<void> {
    if (!KeepAlive.running) {
      return;
    }
    KeepAlive.running = false;
    if (KeepAlive.timer >= 0) {
      clearInterval(KeepAlive.timer);
      KeepAlive.timer = -1;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(ctx);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'stopBackgroundRunning failed: %{public}s', (e as Error).message);
    }
  }
}