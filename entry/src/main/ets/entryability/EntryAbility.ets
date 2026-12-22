import { UIAbility, Want, AbilityConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { i18n } from '@kit.LocalizationKit';
import { SettingsStore, AppPrefs, LANG_ZH, LANG_EN } from '../model/Settings';
import { NtfyHub } from '../service/NtfyHub';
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
    this.applyLanguage();
    this.ensureRunning();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index');
  }

  onForeground(): void {
    // Cold start and doorbell-tap launches both land here right after
    // onCreate; a second poll is harmless (id dedup). Warm resume refreshes
    // the list without waiting for the 60s poll timer.
    NtfyHub.get().pollAll();
  }

  onBackground(): void {
    // continuous task keeps the process alive; nothing to do here
  }

  onDestroy(): void {
    NtfyHub.get().stopAllPublic();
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

  // Apply the saved language preference at every launch so the app opens in
  // the user's chosen language regardless of the system language.
  private applyLanguage(): void {
    SettingsStore.loadPrefs(this.context).then((p: AppPrefs) => {
      if (p.language === LANG_ZH || p.language === LANG_EN) {
        i18n.System.setAppPreferredLanguage(p.language === LANG_ZH ? 'zh-Hans' : 'en-Latn');
      }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'loadPrefs failed: %{public}s', e.message);
    });
  }

  private ensureRunning(): void {
    NtfyHub.get().init(this.context).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'hub init failed: %{public}s', e.message);
    });
  }
}
