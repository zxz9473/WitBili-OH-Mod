<div align="center">

# WitBili-OH（社区改版）

第三方哔哩哔哩鸿蒙手表客户端 · HarmonyOS NEXT 手表（wearable）· ArkTS · API 22+

</div>

> 本仓库是 [@zxz9473](https://github.com/zxz9473) 基于 **[@LecAfyc](https://github.com/LecAfyc)** 的开源项目
> **[LecAfyc/WitBili-OH](https://github.com/LecAfyc/WitBili-OH)** 制作的改版（版本 1.1.18）。
> 原项目以 GPL-3.0 许可证开源，本仓库的源码与安装包遵循同一许可证。

## 致谢

- **特别感谢 [@LecAfyc](https://github.com/LecAfyc) 的开源！** 没有 WitBili-OH 这个项目，就没有这个改版。
  项目的架构、界面以及绝大部分功能都来自原作者的工作，本仓库只是在原作者开源成果之上的个人修改；
  原作者 LecAfyc 也是本仓库的贡献者（Contributor）。
- 感谢原作者在 README 中致谢的 [哔哩终端 BiliTerminal](https://github.com/PianoEthan/BiliTerminal) 提供的 UI 设计参考。
- 感谢 Bilibili 开源的 ijkplayer（LGPLv2.1 及更高版本）与 FFmpeg。

## 下载与安装

- **安装包**：在 [Releases](https://github.com/zxz9473/WitBili-OH-Mod/releases/latest) 下载
  `WitBili-OH-1.1.18-signed.hap`（也可下载完整压缩包 `WitBili-OH-1.1.18-source-and-installer.zip`，
  内容即源码 + 已签名 HAP + `安装说明.md` + `改进说明.md`；Release 附件名只能用英文，故用此名）。
- **签名**：发布证书 + 发布 Profile（Release），**不绑定设备 UDID**，任何兼容的 HarmonyOS 手表都可以安装，
  不需要向作者报备 UDID，也不需要你自己的华为开发者账号。
- **适用设备**：HarmonyOS 6.0.2（API 22）及以上的华为鸿蒙手表（`deviceTypes: wearable`）。
  作者只在 HUAWEI WATCH 5 RTS-AL00（HarmonyOS 6.1）上实测过，其他表款请先确认系统版本。
- **安装方法**：手表开启开发者模式与 HDC 无线调试后，在电脑上用 `hdc` 安装：

  ```powershell
  hdc tconn 手表IP:端口
  hdc -t 手表IP:端口 install -r "安装包\WitBili-OH-1.1.18-signed.hap"
  ```

  详细步骤（含准备、升级、卸载旧签名版、常见问题）见 **[安装说明.md](安装说明.md)**。

## 本版改动（1.1.18 改版）

在原作者 WitBili-OH 的基础上主要做了以下修改，完整说明见 **[改进说明.md](改进说明.md)**：

- **私信通知（新增）**：私信页总开关 + 按联系人白名单，未读增加时发通知/震动，点击通知直达聊天页；
  前台约 100 秒检查一次，后台由 WorkScheduler 延迟任务检查（系统限制约 20 分钟）。
- **后台播放与媒体卡片**：申请 `AUDIO_PLAYBACK` 长时任务，接入 AVSession，手表媒体卡片可控制播放/暂停/进度；
  切后台自动进入“仅音频”模式。
- **表冠操作**：播放页转动表冠调节系统媒体音量（1% 步进）；推荐页、私信会话列表支持表冠滚动。
- **断点续播**：按 `last_play_time` / `last_play_cid` 续播上次进度。
- **更新检查与包名**：关闭作者更新检查；包名改为 `com.zhou.witbili`，版本 1.1.18（1001018）。
- **发布打包**：release 模式编译（`debug:false`）+ 发布证书签名，可直接分享给其他手表安装。

### 功能

- **推荐流** — 首页视频推荐 feed，支持下拉刷新
- **视频播放** — 基于 ijkplayer 的视频播放器，支持多种清晰度
- **弹幕** — 视频弹幕渲染与显示
- **搜索** — 视频与用户搜索，搜索历史
- **用户主页** — 查看用户信息、投稿视频列表
- **评论** — 视频评论浏览与发送
- **动态** — 关注用户的动态流与详情
- **专栏** — 专栏文章阅读
- **私信** — 会话列表与文本消息收发（改版新增私信通知）
- **扫码登录** — 显示二维码，手机哔哩哔哩扫码登录
- **视频操作** — 点赞、投币、收藏

### 截图

![首页推荐](screenshots/screenshot.png)

### 已知问题

- **打开弹幕会导致视频很卡！** 目前仅作默认关闭弹幕处理，暂不修复。
- **解码部分 1080P 视频会很卡！** 可能是 Kirin W80 的锅，目前只能通过手动降分辨率解决。
- 后台私信通知受系统限制：App 存活时约 100 秒检查一次，被系统挂起后约 20 分钟（详见改进说明）。

## 从源码构建

环境：DevEco Studio 26.x，HarmonyOS SDK 26.0.1（compileSdk）/ compatible 6.0.2(22)。

```bash
cd WitBili-OH
ohpm install --all
# JAVA_HOME=<DevEco Studio>/jbr  DEVECO_SDK_HOME=<DevEco Studio>/sdk
node "<DevEco Studio>/tools/hvigor/bin/hvigorw.js" \
  --mode module -p module=entry@default -p product=default -p buildMode=release \
  assembleHap --no-daemon
```

产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`，需使用你自己的发布证书 / Profile 签名
（签名命令与细节见 [改进说明.md](改进说明.md) 第三节）。本仓库不包含任何签名证书、密钥或密码。

## 许可证与声明

- 本项目以 **GNU General Public License v3.0**（[LICENSE](LICENSE)）开源，与上游 LecAfyc/WitBili-OH 保持一致。
- 本项目为第三方社区作品，与哔哩哔哩官方无关，也不是原作者 LecAfyc 的正式发布版本；仅供学习交流，请勿用于商业用途。
- 使用 B 站接口请遵守其服务条款。本应用使用的 ijkplayer / FFmpeg 归其各自版权所有者所有（LGPLv2.1 及更高版本）。

## 贡献者

- **[@LecAfyc](https://github.com/LecAfyc)** — 上游项目 [WitBili-OH](https://github.com/LecAfyc/WitBili-OH) 原作者，感谢开源
- **[@zxz9473](https://github.com/zxz9473)** — 1.1.18 改版维护
