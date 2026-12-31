/**
 * 后台私信检查扩展（WorkScheduler 延迟任务）
 *
 * 系统大约每 20 分钟唤醒一次本扩展（需已开启私信通知且选择了联系人）。
 * 这里从 Preferences 恢复登录 Cookie 与未读基线，轮询会话列表，
 * 有新消息时按白名单发布通知。
 */

import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { common } from '@kit.AbilityKit';
import { restoreCookiesFromJson, getCookieValue } from '../api/CookiesApi';
import { loadMessageBackgroundState, MessageBackgroundState } from '../utils/NotificationStateStore';
import { pollMessageSessionsInBackground } from '../utils/MessageNotification';

export default class MessageCheckExtension extends WorkSchedulerExtensionAbility {
  onWorkStart(work: workScheduler.WorkInfo): void {
    console.info('[MessageCheck] onWorkStart, workId=' + work.workId);
    this.checkMessages(work);
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    console.info('[MessageCheck] onWorkStop, workId=' + work.workId);
  }

  private async checkMessages(work: workScheduler.WorkInfo): Promise<void> {
    try {
      let context: common.Context = this.context;
      let state: MessageBackgroundState = await loadMessageBackgroundState(context);
      console.info('[MessageCheck] enabled=' + state.notificationEnabled + ' seeded=' + state.baselineSeeded);
      if (!state.notificationEnabled) {
        // 总开关已关闭，取消重复任务，避免无谓唤醒
        workScheduler.stopWork(work, true);
        return;
      }
      if (!restoreCookiesFromJson(state.accountJson)) {
        console.warn('[MessageCheck] 没有可用的登录 Cookie，跳过');
        return;
      }
      if (!getCookieValue('DedeUserID')) {
        console.warn('[MessageCheck] 未登录，跳过');
        return;
      }
      await pollMessageSessionsInBackground(context, state.enabledTalkers);
    } catch (e) {
      console.warn('[MessageCheck] 检查失败: ' + String(e));
    }
  }
}
