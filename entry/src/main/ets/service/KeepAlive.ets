import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import runningLock from '@ohos.runningLock';

const TAG: string = 'KeepAlive';
const DOMAIN: number = 0x0001;
const BUNDLE_NAME: string = 'com.ning.ntfylite';

// Keeps the dataTransfer continuous task and a BACKGROUND running lock alive
// so the WebSocket (and therefore content notifications) survives the screen
// being off. Deliberately publishes no notification of its own: the shade
// only carries the doorbell push and per-message content notifications.
export class KeepAlive {
  private static running: boolean = false;
  private static ctx: common.Context | undefined = undefined;
  private static lock: runningLock.RunningLock | undefined = undefined;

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
    await backgroundTaskManager.startBackgroundRunning(ctx, ['dataTransfer'], wa);
    KeepAlive.running = true;
    KeepAlive.acquireLock();
    hilog.info(DOMAIN, TAG, 'background running started (no persistent notification)');
  }

  // Hold a BACKGROUND running lock so the system does not put the process to
  // sleep / freeze it while the screen is off. Reinforces the dataTransfer
  // continuous task for reliable background reception.
  private static async acquireLock(): Promise<void> {
    try {
      const supported = await runningLock.isRunningLockTypeSupported(runningLock.RunningLockType.BACKGROUND);
      if (!supported) {
        hilog.info(DOMAIN, TAG, 'BACKGROUND running lock not supported, skip');
        return;
      }
      KeepAlive.lock = await runningLock.createRunningLock('NtfyLiteKeepAlive', runningLock.RunningLockType.BACKGROUND);
      KeepAlive.lock.hold(-1);
      hilog.info(DOMAIN, TAG, 'background running lock held');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'running lock failed: %{public}s', (e as Error).message);
    }
  }

  static async stop(ctx: common.Context): Promise<void> {
    if (!KeepAlive.running) {
      return;
    }
    KeepAlive.running = false;
    if (KeepAlive.lock) {
      try {
        KeepAlive.lock.unhold();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'running lock unhold failed: %{public}s', (e as Error).message);
      }
      KeepAlive.lock = undefined;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(ctx);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'stopBackgroundRunning failed: %{public}s', (e as Error).message);
    }
  }
}