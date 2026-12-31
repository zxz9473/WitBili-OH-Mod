/**
 * 私信会话列表页
 *
 * 显示用户间的私信会话列表，每项使用 UserCardComponent 渲染。
 */

import { LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { PrivateMessageSession } from '../model/PrivateMessage';
import { UserCard } from '../model/UserCard';
import { UserCardComponentStatic } from '../components/UserCardComponentStatic';
import { getSessions } from '../api/MessageApi';
import { BasicDataSource } from '../utils/BasicDataSource';
import {
  ensureNotificationEnabled,
  sendTestNotification,
  pollMessageSessionsNow
} from '../utils/MessageNotification';
import { saveNotificationConfig } from '../utils/NotificationStateStore';
import { refreshMessageBackgroundCheck } from '../utils/MessageBackgroundCheck';

@Component
export struct MessageListPage {
  @Consume('pageStack') pageStack: NavPathStack;
  // ===== 状态 =====
  @State sessionCount: number = 0;
  private sessionDS: BasicDataSource<PrivateMessageSession> = new BasicDataSource<PrivateMessageSession>();
  @State isLoading: boolean = false;
  @State errorMessage: string = '';
  @State firstLoad: boolean = true;
  @StorageLink('messageNotificationEnabled') private messageNotificationEnabled: boolean = false;
  private sessionScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.loadSessions();
    // 检查后台任务是否与当前开关状态一致（例如应用升级/重启后任务丢失）
    refreshMessageBackgroundCheck();
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          this.HeaderBar()
          this.MainContent()
        }
        .width('100%').height('100%')
        .padding({
          left: 16,
          right: 16,
          top: 8,
          bottom: 16
        })
      }
      .width('100%').height('100%')
    }
    .height('100%')
    .width('100%')
    .hideBackButton(true)
    .hideTitleBar(true)
    .backgroundImage($r("app.media.oobe"))
  }

  // ==========================
  //        顶栏
  // ==========================
  @Builder
  HeaderBar() {
    Column({ space: 4 }) {
      Row() {
        Row() {
          Circle().width(8).height(8).fill('#FB7299')
          Text('私信').fontSize(16).fontColor('#EEEEEE')
            .fontWeight(FontWeight.Medium).margin({ left: 4 })
        }
        .onClick(() => {
          this.showNavMenu();
        })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ top: 8, bottom: 4 })
      .justifyContent(FlexAlign.Center)

      Row({ space: 8 }) {
        Text('私信通知').fontSize(11).fontColor('#AAAAAA')
        Toggle({ type: ToggleType.Switch, isOn: this.messageNotificationEnabled })
          .selectedColor('#FB7299')
          .onChange((isOn: boolean) => {
            this.onMessageNotificationChange(isOn);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ bottom: 2 })

      if (this.messageNotificationEnabled) {
        Text('还要在聊天页打开「接收通知」，只通知你选择的人')
          .fontSize(9)
          .fontColor('#888888')
          .textAlign(TextAlign.Center)
          .width('100%')
        Text('App 打开时 100 秒检查；后台约 20 分钟一次')
          .fontSize(9)
          .fontColor('#666666')
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ bottom: 4 })
      }
    }
    .width('100%')
  }

  // ==========================
  //        主内容区
  // ==========================
  @Builder
  MainContent() {
    if (this.firstLoad && this.isLoading) {
      Column() {
        LoadingProgress().width(40).height(40).color('#FB7299')
        Text('加载中...').fontSize(15).fontColor('#666666').margin({ top: 12 })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else if (this.sessionCount === 0) {
      Column() {
        Text('暂无私信').fontSize(16).fontColor('#888888')
        if (this.errorMessage) {
          Text(this.errorMessage)
            .fontSize(14)
            .fontColor('#666666')
            .textAlign(TextAlign.Center)
            .margin({ top: 8 })
            .lineHeight(20)
        }
        Text('点击刷新').fontSize(13).fontColor('#FB7299').margin({ top: 16 })
          .onClick(() => {
            this.loadSessions();
          })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      List({ space: 8, scroller: this.sessionScroller }) {
        LazyForEach(this.sessionDS, (session: PrivateMessageSession) => {
          ListItem() {
            UserCardComponentStatic({
              card: new UserCard(session.talkerName, session.talkerAvatar, session.talkerId),
              extraInfo: session.lastMsgContent,
              baseFontSize: 13
            })
              .onClick(() => {
                console.info('[MessageListPage] 点击会话: ' + session.talkerId + ' ' + session.talkerName);
                let chatParam: Record<string, Object> = {
                  'talkerId': session.talkerId,
                  'talkerName': session.talkerName,
                  'talkerAvatar': session.talkerAvatar
                };
                this.pageStack.pushPath({ name: 'ChatPage', param: chatParam });
              })
          }
        }, (session: PrivateMessageSession) => session.talkerId.toString())
      }
      .width('100%')
      .height('100%')
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(20) })
      .id('messageSessionList')
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
      .cachedCount(1)
      .onDigitalCrown((event: CrownEvent) => {
        event.stopPropagation();
        this.sessionScroller.scrollBy(0, event.degree * 2);
      })
    }
  }

  // ===== 私信通知开关 =====

  private onMessageNotificationChange(enabled: boolean): void {
    this.messageNotificationEnabled = enabled;
    let ctx: common.UIAbilityContext | undefined =
      AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
    if (!enabled) {
      if (ctx) {
        saveNotificationConfig(ctx, false, AppStorage.get<string>('enabledTalkers') || '[]', true);
      }
      refreshMessageBackgroundCheck();
      return;
    }
    this.enableMessageNotifications();
  }

  private async enableMessageNotifications(): Promise<void> {
    let ctx: common.UIAbilityContext | undefined =
      AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
    if (!ctx) {
      return;
    }
    let granted: boolean = await ensureNotificationEnabled(ctx);
    if (!granted) {
      this.messageNotificationEnabled = false;
      saveNotificationConfig(ctx, false, AppStorage.get<string>('enabledTalkers') || '[]', true);
      refreshMessageBackgroundCheck();
      this.getUIContext().getPromptAction().showToast({
        message: '请在系统设置中允许 WitBili 通知',
        duration: 3000
      });
      return;
    }
    // 重新建立未读基线，避免把开启之前的旧消息补发一遍
    await saveNotificationConfig(ctx, true, AppStorage.get<string>('enabledTalkers') || '[]', true);
    await sendTestNotification();
    await pollMessageSessionsNow(ctx);
    refreshMessageBackgroundCheck();
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('messageSessionList');
      } catch (e) {
        console.warn('[MessageListPage] request focus failed: ' + String(e));
      }
    }, 300);
  }

  // ===== 数据加载 =====
  private async loadSessions(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';

    try {
      let list: PrivateMessageSession[] = await getSessions();
      this.sessionDS.resetData(list);
      this.sessionCount = this.sessionDS.totalCount();
      this.firstLoad = false;
      if (list.length === 0) {
        this.errorMessage = '暂无用户私信会话';
      }
    } catch (e) {
      console.error('[MessageListPage] 加载失败: ' + String(e));
      this.errorMessage = '网络开小差了\n下拉重试';
      this.firstLoad = false;
    } finally {
      this.isLoading = false;
    }
  }

  // ===== 显示导航菜单 =====
  private showNavMenu(): void {
    this.pageStack.pushPath({ name: 'Menu' });
  }
}
