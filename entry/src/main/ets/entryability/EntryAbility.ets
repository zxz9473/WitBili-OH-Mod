import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { startMessagePolling, stopMessagePolling } from '../utils/MessageNotification';
import { stopBackgroundPlayback } from '../utils/BackgroundPlayback';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 初始化持久化存储：账户凭据（cookies）
    // 需在组件使用 AppStorage 之前调用

    AppStorage.setOrCreate('appIsBackground', false);
    AppStorage.setOrCreate('activeChatTalkerId', 0);
    this.handleNotificationWant(want);

    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    stopMessagePolling();
    stopBackgroundPlayback(this.context);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onNewWant');
    this.handleNotificationWant(want);
  }

  /** 处理通知点击带来的路由参数 */
  private handleNotificationWant(want: Want): void {
    try {
      let params: Record<string, Object> | undefined = want.parameters as Record<string, Object> | undefined;
      if (!params) {
        return;
      }
      let route: string = (params['route'] as string) || '';
      if (!route) {
        return;
      }
      let payload: Record<string, Object> = {
        'route': route,
        'talkerId': (params['talkerId'] as number) ?? 0,
        'talkerName': (params['talkerName'] as string) ?? '',
        'talkerAvatar': (params['talkerAvatar'] as string) ?? ''
      };
      AppStorage.setOrCreate('pendingNotificationRoute', JSON.stringify(payload));
      hilog.info(DOMAIN, 'testTag', 'notification route: %{public}s', route);
    } catch (e) {
      console.warn('[EntryAbility] 解析通知路由失败: ' + String(e));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // 私信通知默认关闭，用户打开开关时再申请通知权限
      startMessagePolling(this.context);
    });
    let isKeepScreenOn: boolean = true;
    try {
      window.getLastWindow(this.context, (err: BusinessError, data) => {
        const errCode: number = err.code;
        if (errCode) {
          console.error(`Failed to obtain the top window. Cause code: ${err.code}, message: ${err.message}`);
          return;
        }
        console.info(`Succeeded in obtaining the top window. Window id: ${data.getWindowProperties().id}`);
        data.setWindowKeepScreenOn(isKeepScreenOn, (err: BusinessError) => {
          const errCode: number = err.code;
          if (errCode) {
            console.error('Failed to set the screen to be always on. Cause: ' + JSON.stringify(err));
            return;
          }
          console.info('Succeeded in setting the screen to be always on.');
        });
      });
    } catch (exception) {
      console.error('Failed to set the screen to be always on. Cause: ' + JSON.stringify(exception));
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    let context: common.UIAbilityContext = this.context;
    AppStorage.setOrCreate("UiAbilityContext", context);
    AppStorage.setOrCreate('appIsBackground', false);
    startMessagePolling(this.context);
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    AppStorage.setOrCreate('appIsBackground', true);
  }
}
