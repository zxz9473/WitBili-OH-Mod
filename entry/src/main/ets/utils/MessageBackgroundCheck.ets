/**
 * 后台私信检查（WorkScheduler 延迟任务）
 *
 * HarmonyOS 限制：重复任务间隔必须 ≥ 20 分钟，且实际执行时机由系统调度决定。
 * App 被挂起后无法做到 100 秒检查；100 秒轮询只在 App 存活时生效。
 */

import { workScheduler } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';

const WORK_ID: number = 1005;
/** 旧版本实验用的一次性任务 ID，启动时清理 */
const LEGACY_WORK_IDS: number[] = [1001, 1002];
const BUNDLE_NAME: string = 'com.zhou.witbili';
const EXTENSION_ABILITY: string = 'MessageCheckExtension';
/** 系统允许的最小重复间隔：20 分钟 */
const REPEAT_INTERVAL_MS: number = 20 * 60 * 1000;

function buildWork(): workScheduler.WorkInfo {
  return buildWorkById(WORK_ID);
}

function buildWorkById(workId: number): workScheduler.WorkInfo {
  let work: workScheduler.WorkInfo = {
    workId: workId,
    bundleName: BUNDLE_NAME,
    abilityName: EXTENSION_ABILITY,
    networkType: workScheduler.NetworkType.NETWORK_TYPE_ANY,
    isRepeat: true,
    repeatCycleTime: REPEAT_INTERVAL_MS,
    isPersisted: false
  };
  return work;
}

/** 清理旧版本遗留的一次性任务 */
function cleanupLegacyWorks(): void {
  for (let i: number = 0; i < LEGACY_WORK_IDS.length; i++) {
    try {
      workScheduler.stopWork(buildWorkById(LEGACY_WORK_IDS[i]), true);
    } catch (e) {
      // 不存在时忽略
    }
  }
}

function startWorkSafe(): void {
  try {
    workScheduler.startWork(buildWork());
    console.info('[MessageBackgroundCheck] 已注册后台私信检查任务（20 分钟）');
  } catch (e) {
    let err = e as BusinessError;
    if (err.code === 9700005 && err.message.indexOf('already added') >= 0) {
      console.info('[MessageBackgroundCheck] 后台任务已存在');
    } else {
      console.warn('[MessageBackgroundCheck] 注册失败: ' + err.code + ' ' + err.message);
    }
  }
}

/** 注册后台检查任务（已存在则不重复注册，避免重置计时） */
export function scheduleMessageBackgroundCheck(): void {
  cleanupLegacyWorks();
  workScheduler.getWorkStatus(WORK_ID).then(() => {
    console.info('[MessageBackgroundCheck] 后台任务已存在，跳过注册');
  }).catch((e: BusinessError) => {
    if (e.code === 9700004) {
      // 任务不存在，正常注册
      startWorkSafe();
    } else {
      console.warn('[MessageBackgroundCheck] 查询任务状态失败: ' + e.code + ' ' + e.message);
      startWorkSafe();
    }
  });
}

/** 取消后台检查任务 */
export function cancelMessageBackgroundCheck(): void {
  cleanupLegacyWorks();
  try {
    workScheduler.stopWork(buildWork(), true);
    console.info('[MessageBackgroundCheck] 已取消后台私信检查任务');
  } catch (e) {
    let err = e as BusinessError;
    if (err.code === 9700004) {
      console.info('[MessageBackgroundCheck] 后台任务不存在，无需取消');
    } else {
      console.warn('[MessageBackgroundCheck] 取消失败: ' + err.code + ' ' + err.message);
    }
  }
}

/** 根据当前总开关和联系人白名单，决定注册还是取消 */
export function refreshMessageBackgroundCheck(): void {
  let master: boolean = AppStorage.get<boolean>('messageNotificationEnabled') === true;
  let hasTalkers: boolean = false;
  try {
    let raw: string = AppStorage.get<string>('enabledTalkers') || '[]';
    let arr: number[] = JSON.parse(raw) as number[];
    hasTalkers = Array.isArray(arr) && arr.length > 0;
  } catch (e) {
    hasTalkers = false;
  }
  if (master && hasTalkers) {
    scheduleMessageBackgroundCheck();
  } else {
    cancelMessageBackgroundCheck();
  }
}
