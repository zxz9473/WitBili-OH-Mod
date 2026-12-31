/**
 * 私信新消息本地通知
 *
 * 说明：项目没有服务器，无法做真正的推送。
 *  - App 在前台（或正在后台播放音频）时：每 100 秒轮询一次私信会话列表。
 *  - App 被系统挂起后：由 WorkScheduler 延迟任务尝试按 100 秒唤醒；
 *    系统不允许短间隔时会自动回退到 20 分钟 / 2 小时。
 * 只有在聊天页单独打开“接收通知”的联系人才会收到提醒。
 */

import { notificationManager } from '@kit.NotificationKit';
import { common, wantAgent, Want, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import vibrator from '@ohos.vibrator';
import { getCookieValue } from '../api/CookiesApi';
import { getSessions } from '../api/MessageApi';
import { PrivateMessageSession } from '../model/PrivateMessage';
import {
  loadMessageBackgroundState,
  saveMessageBackgroundState,
  saveBaselineState,
  MessageBackgroundState
} from './NotificationStateStore';

/** App 存活时的检查间隔：100 秒 */
const POLL_INTERVAL_MS: number = 100000;
const NOTIFICATION_ID_BASE: number = 10000;
const TEST_NOTIFICATION_ID: number = 10199;
const PREVIEW_MAX_LEN: number = 60;

/** 本应用固定身份（通知点击后重新拉起主 Ability） */
const APP_BUNDLE_NAME: string = 'com.zhou.witbili';
const APP_ABILITY_NAME: string = 'EntryAbility';

let pollTimerId: number = -1;
let polling: boolean = false;

/** 通知总开关（默认关闭，由私信页的开关控制） */
function isMessageNotificationEnabled(): boolean {
  return AppStorage.get<boolean>('messageNotificationEnabled') === true;
}

/** 某个人是否开启了私信通知（白名单，默认关闭） */
export function isTalkerNotificationEnabled(talkerId: number): boolean {
  return isTalkerInList(talkerId, AppStorage.get<string>('enabledTalkers') || '[]');
}

function isTalkerInList(talkerId: number, raw: string): boolean {
  try {
    let arr: number[] = JSON.parse(raw) as number[];
    if (Array.isArray(arr)) {
      for (let i: number = 0; i < arr.length; i++) {
        if (arr[i] === talkerId) {
          return true;
        }
      }
    }
  } catch (e) {
    console.warn('[MessageNotification] 解析 enabledTalkers 失败: ' + String(e));
  }
  return false;
}

function hasEnabledTalkers(raw: string): boolean {
  try {
    let arr: number[] = JSON.parse(raw) as number[];
    return Array.isArray(arr) && arr.length > 0;
  } catch (e) {
    return false;
  }
}

/** 单独开关某个人私信通知 */
export function setTalkerNotificationEnabled(talkerId: number, enabled: boolean): void {
  try {
    let raw: string = AppStorage.get<string>('enabledTalkers') || '[]';
    let arr: number[] = JSON.parse(raw) as number[];
    if (!Array.isArray(arr)) {
      arr = [];
    }
    let index: number = arr.indexOf(talkerId);
    if (enabled && index < 0) {
      arr.push(talkerId);
    } else if (!enabled && index >= 0) {
      arr.splice(index, 1);
    }
    AppStorage.setOrCreate('enabledTalkers', JSON.stringify(arr));
    console.info('[MessageNotification] talker ' + talkerId + ' notification=' + enabled);
  } catch (e) {
    console.warn('[MessageNotification] 更新 enabledTalkers 失败: ' + String(e));
  }
}

function vibrateForMessage(): void {
  try {
    vibrator.startVibration({
      type: 'time',
      duration: 300
    }, {
      id: 0,
      usage: 'notification'
    });
  } catch (e) {
    console.warn('[MessageNotification] 震动失败: ' + String(e));
  }
}

/** 请求/检查通知权限（用户打开开关时调用） */
export async function ensureNotificationEnabled(context: common.UIAbilityContext): Promise<boolean> {
  try {
    let enabled: boolean = await notificationManager.isNotificationEnabled();
    console.info('[MessageNotification] 当前通知权限=' + enabled);
    if (!enabled) {
      await notificationManager.requestEnableNotification(context);
      enabled = await notificationManager.isNotificationEnabled();
      console.info('[MessageNotification] 请求后通知权限=' + enabled);
    }
    return enabled;
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[MessageNotification] 通知权限申请失败: ' + err.code + ' ' + err.message);
    return false;
  }
}

/** 启动私信轮询（重复调用安全；开关关闭时轮询会直接跳过） */
export function startMessagePolling(context: common.Context): void {
  if (pollTimerId !== -1) {
    return;
  }
  console.info('[MessageNotification] 私信轮询已启动, enabled=' + isMessageNotificationEnabled());
  pollWithUiState(context);
  pollTimerId = setInterval(() => {
    pollWithUiState(context);
  }, POLL_INTERVAL_MS);
}

/** 停止私信轮询 */
export function stopMessagePolling(): void {
  if (pollTimerId !== -1) {
    clearInterval(pollTimerId);
    pollTimerId = -1;
    console.info('[MessageNotification] 私信轮询已停止');
  }
}

/** 立即轮询一次（打开通知开关后调用） */
export async function pollMessageSessionsNow(context: common.Context): Promise<void> {
  await pollWithUiState(context);
}

interface PollSettings {
  enabled: boolean;
  enabledTalkersJson: string;
  accountJson: string;
  activeTalkerId: number;
  /** 是否来自 WorkScheduler 后台扩展进程 */
  background: boolean;
}

function readUiSettings(): PollSettings {
  return {
    enabled: isMessageNotificationEnabled(),
    enabledTalkersJson: AppStorage.get<string>('enabledTalkers') || '[]',
    accountJson: AppStorage.get<string>('AccountData') || 'null',
    activeTalkerId: AppStorage.get<number>('activeChatTalkerId') ?? 0,
    background: false
  };
}

async function pollWithUiState(context: common.Context): Promise<void> {
  await pollMessageSessions(context, readUiSettings());
}

/**
 * 后台任务（WorkSchedulerExtension）专用轮询：
 * 没有 AppStorage，由调用方提供联系人列表，Cookie 已提前恢复。
 */
export async function pollMessageSessionsInBackground(context: common.Context,
  enabledTalkersJson: string): Promise<void> {
  if (!hasEnabledTalkers(enabledTalkersJson)) {
    return;
  }
  let state: MessageBackgroundState = await loadMessageBackgroundState(context);
  if (!state.notificationEnabled) {
    return;
  }
  let settings: PollSettings = {
    enabled: true,
    enabledTalkersJson: enabledTalkersJson,
    accountJson: state.accountJson,
    activeTalkerId: 0,
    background: true
  };
  await pollMessageSessions(context, settings);
}

function parseBaseline(raw: string): Map<number, number> {
  let map: Map<number, number> = new Map<number, number>();
  try {
    let obj: Record<string, number> = JSON.parse(raw) as Record<string, number>;
    let keys: string[] = Object.keys(obj);
    for (let i: number = 0; i < keys.length; i++) {
      let id: number = Number(keys[i]);
      if (!isNaN(id)) {
        map.set(id, Number(obj[keys[i]]) || 0);
      }
    }
  } catch (e) {
    console.warn('[MessageNotification] 解析未读基线失败: ' + String(e));
  }
  return map;
}

function baselineToJson(map: Map<number, number>): string {
  let obj: Record<string, number> = {};
  map.forEach((value: number, key: number) => {
    obj[String(key)] = value;
  });
  return JSON.stringify(obj);
}

async function pollMessageSessions(context: common.Context, settings: PollSettings): Promise<void> {
  if (polling) {
    return;
  }
  if (!settings.enabled) {
    return;
  }
  // 未登录时不用轮询
  if (!getCookieValue('DedeUserID')) {
    return;
  }
  polling = true;
  try {
    let sessions: PrivateMessageSession[] = await getSessions(false);
    let state: MessageBackgroundState = await loadMessageBackgroundState(context);
    let baseline: Map<number, number> = parseBaseline(state.unreadBaseline);
    let seeded: boolean = state.baselineSeeded;
    console.info('[MessageNotification] 轮询到 ' + sessions.length + ' 个会话, seeded=' + seeded);

    for (let i: number = 0; i < sessions.length; i++) {
      let session: PrivateMessageSession = sessions[i];
      let unread: number = session.unreadCount;
      let prev: number | undefined = baseline.get(session.talkerId);

      if (!seeded || prev === undefined) {
        // 首次轮询或新会话：只记录基线，避免把历史未读全部弹一遍
        baseline.set(session.talkerId, unread);
        if (seeded && unread > 0 && session.talkerId !== settings.activeTalkerId
          && isTalkerInList(session.talkerId, settings.enabledTalkersJson)) {
          console.info('[MessageNotification] 新会话未读: ' + session.talkerName + ' unread=' + unread);
          await publishMessageNotification(session);
        }
        continue;
      }

      if (unread > prev) {
        baseline.set(session.talkerId, unread);
        console.info('[MessageNotification] 未读增加: ' + session.talkerName + ' ' + prev + '→' + unread);
        if (session.talkerId !== settings.activeTalkerId
          && isTalkerInList(session.talkerId, settings.enabledTalkersJson)) {
          await publishMessageNotification(session);
        } else if (!isTalkerInList(session.talkerId, settings.enabledTalkersJson)) {
          console.info('[MessageNotification] 未开启该会话通知: ' + session.talkerName);
        }
      } else if (unread !== prev) {
        // 未读数下降（已读）时同步基线
        baseline.set(session.talkerId, unread);
      }
    }

    // 保存基线与当前配置，供下一次轮询（包括后台任务进程）使用
    let newBaseline: string = baselineToJson(baseline);
    let changed: boolean = !seeded
      || newBaseline !== state.unreadBaseline
      || state.accountJson !== settings.accountJson
      || state.enabledTalkers !== settings.enabledTalkersJson
      || state.notificationEnabled !== settings.enabled;
    if (changed) {
      if (settings.background) {
        // 后台进程只更新基线，避免用旧快照覆盖主进程写入的 Cookie/开关/联系人
        await saveBaselineState(context, newBaseline, true);
      } else {
        state.accountJson = settings.accountJson;
        state.notificationEnabled = settings.enabled;
        state.enabledTalkers = settings.enabledTalkersJson;
        state.unreadBaseline = newBaseline;
        state.baselineSeeded = true;
        await saveMessageBackgroundState(context, state);
      }
    }
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[MessageNotification] 轮询私信失败: ' + err.code + ' ' + err.message);
  } finally {
    polling = false;
  }
}

function buildPreview(session: PrivateMessageSession): string {
  let preview: string = session.lastMsgContent || '你收到一条新私信';
  if (preview.length > PREVIEW_MAX_LEN) {
    preview = preview.substring(0, PREVIEW_MAX_LEN) + '...';
  }
  return preview;
}

/** 发一条测试通知，用于确认权限、通知展示和震动是否正常 */
export async function sendTestNotification(): Promise<void> {
  try {
    let want: Want = {
      bundleName: APP_BUNDLE_NAME,
      abilityName: APP_ABILITY_NAME
    };
    let info: wantAgent.WantAgentInfo = {
      wants: [want],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 999,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    let agent: WantAgent = await wantAgent.getWantAgent(info);

    let request: notificationManager.NotificationRequest = {
      id: TEST_NOTIFICATION_ID,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: 'WitBili',
          text: '私信通知已开启'
        }
      },
      notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
      wantAgent: agent
    };

    vibrateForMessage();
    await notificationManager.publish(request);
    console.info('[MessageNotification] 测试通知已发送');
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[MessageNotification] 测试通知失败: ' + err.code + ' ' + err.message);
  }
}

async function publishMessageNotification(session: PrivateMessageSession): Promise<void> {
  try {
    let talkerName: string = session.talkerName || '新私信';

    let want: Want = {
      bundleName: APP_BUNDLE_NAME,
      abilityName: APP_ABILITY_NAME,
      parameters: {
        'route': 'ChatPage',
        'talkerId': session.talkerId,
        'talkerName': session.talkerName,
        'talkerAvatar': session.talkerAvatar
      }
    };
    let info: wantAgent.WantAgentInfo = {
      wants: [want],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 1000 + (session.talkerId % 100000),
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    let agent: WantAgent = await wantAgent.getWantAgent(info);

    let request: notificationManager.NotificationRequest = {
      id: NOTIFICATION_ID_BASE + (session.talkerId % 100000),
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: talkerName,
          text: buildPreview(session)
        }
      },
      notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
      wantAgent: agent
    };

    vibrateForMessage();
    await notificationManager.publish(request);
    console.info('[MessageNotification] 已通知新私信: ' + talkerName);
  } catch (e) {
    let err = e as BusinessError;
    console.warn('[MessageNotification] 发布通知失败: ' + err.code + ' ' + err.message);
  }
}

/** 打开某个联系人的聊天页时，清除该联系人的通知 */
export function cancelTalkerNotification(talkerId: number): void {
  try {
    notificationManager.cancel(NOTIFICATION_ID_BASE + (talkerId % 100000));
  } catch (e) {
    console.warn('[MessageNotification] 清除通知失败: ' + String(e));
  }
}
