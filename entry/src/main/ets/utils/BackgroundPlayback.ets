/**
 * 后台播放长时任务
 *
 * 作用：向系统申请 AUDIO_PLAYBACK 类型的长时任务，使 App 在 Watch 5
 * 息屏/退到后台时不被挂起，IJKPlayer / AVPlayer 的音频可以继续播放。
 *
 * 注意：startBackgroundRunning 需要 ohos.permission.KEEP_BACKGROUND_RUNNING，
 * 且 ability 的 module.json5 中要声明 backgroundModes: ["audioPlayback"]。
 */

import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, Want, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

let isRunning: boolean = false;
let isStarting: boolean = false;

/** 申请后台播放长时任务（重复调用安全） */
export async function startBackgroundPlayback(context: common.UIAbilityContext): Promise<void> {
  if (isRunning || isStarting) {
    return;
  }
  isStarting = true;
  try {
    let want: Want = {
      bundleName: context.abilityInfo.bundleName,
      abilityName: context.abilityInfo.name
    };
    let info: wantAgent.WantAgentInfo = {
      wants: [want],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 100,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    let agent: WantAgent = await wantAgent.getWantAgent(info);
    await backgroundTaskManager.startBackgroundRunning(
      context,
      backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
      agent
    );
    isRunning = true;
    console.info('[BackgroundPlayback] 后台播放长时任务已启动');
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[BackgroundPlayback] 启动后台播放失败: ' + err.code + ' ' + err.message);
  } finally {
    isStarting = false;
  }
}

/** 停止后台播放长时任务（重复调用安全） */
export async function stopBackgroundPlayback(context: common.UIAbilityContext): Promise<void> {
  if (!isRunning) {
    return;
  }
  try {
    await backgroundTaskManager.stopBackgroundRunning(context);
    isRunning = false;
    console.info('[BackgroundPlayback] 后台播放长时任务已停止');
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[BackgroundPlayback] 停止后台播放失败: ' + err.code + ' ' + err.message);
  }
}

export function isBackgroundPlaybackRunning(): boolean {
  return isRunning;
}
