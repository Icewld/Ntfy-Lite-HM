import { UIAbility, Want, AbilityConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SettingsStore, NtfySettings } from '../model/Settings';
import { NtfyConnection } from '../service/NtfyConnection';
import { KeepAlive } from '../service/KeepAlive';
import { PushRegister } from '../push/PushRegister';
import { PushBackground } from '../push/PushBackground';

const TAG: string = 'EntryAbility';
const DOMAIN: number = 0x0001;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.ensureNotificationPermission();
    // Background (push-type 6) messages are cached on the device while the
    // app is not in the foreground; this callback fires once the app starts
    // so we can decrypt and raise a local notification.
    PushBackground.register(this);
    this.ensureRunning();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index');
  }

  onForeground(): void {
    this.ensureRunning();
  }

  onBackground(): void {
    // continuous task keeps the process alive; nothing to do here
  }

  onDestroy(): void {
    NtfyConnection.get().stop();
    KeepAlive.stop(this.context).catch(() => {
    });
  }

  private ensureNotificationPermission(): void {
    notificationManager.isNotificationEnabled().then((enabled: boolean) => {
      if (!enabled) {
        notificationManager.requestEnableNotification(this.context).catch((e: Error) => {
          hilog.warn(DOMAIN, TAG, 'requestEnableNotification failed: %{public}s', e.message);
        });
      }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'isNotificationEnabled failed: %{public}s', e.message);
    });
  }

  private ensureRunning(): void {
    SettingsStore.load(this.context).then((s: NtfySettings) => {
      if (!s.enabled || s.topics.length === 0 || s.server.length === 0) {
        return;
      }
      KeepAlive.start(this.context).catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'KeepAlive start failed: %{public}s', e.message);
      });
      NtfyConnection.get().start(this.context, s).catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'connection start failed: %{public}s', e.message);
      });
      PushRegister.register(this.context);
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'settings load failed: %{public}s', e.message);
    });
  }
}