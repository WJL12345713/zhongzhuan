import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.KeepAlive';

export class BackgroundKeepAlive {
  private static context: common.UIAbilityContext | undefined = undefined;
  private static runningTask: boolean = false;

  static init(context: common.UIAbilityContext): void {
    BackgroundKeepAlive.context = context;
  }

  static async start(): Promise<void> {
    const context = BackgroundKeepAlive.context;
    if (!context || BackgroundKeepAlive.runningTask) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: context.applicationInfo.name,
            abilityName: 'EntryAbility'
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 1001,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'], agent);
      BackgroundKeepAlive.runningTask = true;
      hilog.info(DOMAIN, TAG, 'background running started');
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `background running start failed: ${err.code} ${err.message}`);
    }
  }

  static async stop(): Promise<void> {
    const context = BackgroundKeepAlive.context;
    if (!context || !BackgroundKeepAlive.runningTask) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      BackgroundKeepAlive.runningTask = false;
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `background running stop failed: ${err.code}`);
      BackgroundKeepAlive.runningTask = false;
    }
  }

  static dispose(): void {
    BackgroundKeepAlive.stop();
    BackgroundKeepAlive.context = undefined;
  }
}
