/**
 * 私信通知状态存储
 *
 * UIAbility 与 WorkSchedulerExtensionAbility 可能运行在不同进程，
 * AppStorage 无法跨进程共享，因此用 Preferences 文件保存后台检查所需的状态：
 * 登录 Cookie、通知总开关、接收通知的联系人列表、各会话未读基线。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const STORE_NAME: string = 'witbili_message_bg';
const KEY_ACCOUNT: string = 'accountJson';
const KEY_MASTER: string = 'notificationEnabled';
const KEY_TALKERS: string = 'enabledTalkers';
const KEY_BASELINE: string = 'unreadBaseline';
const KEY_SEEDED: string = 'baselineSeeded';

export interface MessageBackgroundState {
  /** AccountData（登录 Cookie JSON） */
  accountJson: string;
  /** 通知总开关 */
  notificationEnabled: boolean;
  /** 接收通知的联系人 talkerId 数组（JSON） */
  enabledTalkers: string;
  /** 各会话未读数基线（JSON 对象，talkerId -> unread） */
  unreadBaseline: string;
  /** 是否已经建立过基线（首次轮询只记录基线，不发通知） */
  baselineSeeded: boolean;
}

/**
 * 每次都从磁盘重新加载。
 * UI 进程与 WorkScheduler 扩展进程会同时读写这个文件，复用进程内缓存
 * 可能导致一方用旧数据覆盖另一方刚写入的未读基线。
 */
async function getStore(context: common.Context): Promise<preferences.Preferences> {
  try {
    preferences.removePreferencesFromCacheSync(context, { name: STORE_NAME });
  } catch (e) {
    // 缓存里没有该实例时会抛错，忽略即可
  }
  return preferences.getPreferences(context, { name: STORE_NAME });
}

export async function loadMessageBackgroundState(context: common.Context): Promise<MessageBackgroundState> {
  let fallback: MessageBackgroundState = {
    accountJson: 'null',
    notificationEnabled: false,
    enabledTalkers: '[]',
    unreadBaseline: '{}',
    baselineSeeded: false
  };
  try {
    let p: preferences.Preferences = await getStore(context);
    fallback.accountJson = await p.get(KEY_ACCOUNT, 'null') as string;
    fallback.notificationEnabled = await p.get(KEY_MASTER, false) as boolean;
    fallback.enabledTalkers = await p.get(KEY_TALKERS, '[]') as string;
    fallback.unreadBaseline = await p.get(KEY_BASELINE, '{}') as string;
    fallback.baselineSeeded = await p.get(KEY_SEEDED, false) as boolean;
    return fallback;
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[NotificationState] 读取失败: ' + err.code + ' ' + err.message);
    return fallback;
  }
}

export async function saveMessageBackgroundState(context: common.Context,
  state: MessageBackgroundState): Promise<void> {
  try {
    let p: preferences.Preferences = await getStore(context);
    await p.put(KEY_ACCOUNT, state.accountJson);
    await p.put(KEY_MASTER, state.notificationEnabled);
    await p.put(KEY_TALKERS, state.enabledTalkers);
    await p.put(KEY_BASELINE, state.unreadBaseline);
    await p.put(KEY_SEEDED, state.baselineSeeded);
    await p.flush();
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[NotificationState] 保存失败: ' + err.code + ' ' + err.message);
  }
}

/**
 * 只写入未读基线（WorkScheduler 扩展进程使用）。
 * 不碰登录 Cookie / 开关 / 联系人，避免用扩展进程里的旧快照覆盖主进程刚写入的新值。
 */
export async function saveBaselineState(context: common.Context, unreadBaseline: string,
  seeded: boolean): Promise<void> {
  try {
    let p: preferences.Preferences = await getStore(context);
    await p.put(KEY_BASELINE, unreadBaseline);
    await p.put(KEY_SEEDED, seeded);
    await p.flush();
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[NotificationState] 保存未读基线失败: ' + err.code + ' ' + err.message);
  }
}

/**
 * 保存通知开关/联系人配置。
 * resetBaseline 为 true 时清空未读基线，下次轮询会重新建立基线（避免补发旧消息）。
 */
export async function saveNotificationConfig(context: common.Context, notificationEnabled: boolean,
  enabledTalkers: string, resetBaseline: boolean): Promise<void> {
  let state: MessageBackgroundState = await loadMessageBackgroundState(context);
  state.notificationEnabled = notificationEnabled;
  state.enabledTalkers = enabledTalkers;
  if (resetBaseline) {
    state.unreadBaseline = '{}';
    state.baselineSeeded = false;
  }
  await saveMessageBackgroundState(context, state);
}

/** 更新登录 Cookie 快照（供后台任务读取） */
export async function saveAccountSnapshot(context: common.Context, accountJson: string): Promise<void> {
  let state: MessageBackgroundState = await loadMessageBackgroundState(context);
  state.accountJson = accountJson;
  await saveMessageBackgroundState(context, state);
}
