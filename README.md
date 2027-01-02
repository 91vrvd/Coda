<div align="center">

<img src="docs/assets/icon.png" width="88" height="88" alt="Coda 7obu 增强版图标">

# Coda 7obu 增强版 · Apple

原生 iPhone / iPad / macOS 音乐客户端（iOS 16+ · macOS 15+）。

基于 [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) 的开源增强版（AGPL-3.0）

**中文** | [English](README_EN.md)

[![AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue?style=flat-square)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platform-iOS_%7C_iPadOS_%7C_macOS-black?style=flat-square)](#下载)

</div>

---

## 下载

<!-- DOWNLOADS:START -->
**最新版本：v1.7.4 · Apple 端**

<table width="100%">
<tr>
<td width="50%" valign="top">
<b>iPhone / iPad</b><br>
iOS / iPadOS 16+ · 含桌面小组件<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.7.4/Coda-1.7.4-iOS.ipa"><b>下载 IPA</b></a> · <a href="https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json">AltStore 源</a>
</td>
<td width="50%" valign="top">
<b>macOS</b><br>
macOS 15+ · Apple 芯片与 Intel 通用<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.7.4/Coda-1.7.4-macOS-Universal.zip"><b>下载 Universal ZIP</b></a>
</td>
</tr>
</table>

<sub>累计下载 4,455 · iOS 4,179 · macOS 276 · 每日更新</sub>
<!-- DOWNLOADS:END -->

> 需要 Windows 10/11 或 Android 8.0+ 版本？请前往独立仓库：[91vrvd/Coda-CrossPlatform](https://github.com/91vrvd/Coda-CrossPlatform)

<sub>iOS 安装提醒：侧载签名时请勿开启「移除 embedded」，改主 Bundle ID 请同步修改小组件 ID。详见 [安装指南](docs/INSTALL.md)。</sub>

## 功能一览

本软件面向 iPhone、iPad 与 Mac 提供原生 SwiftUI 音乐体验，聚集了：**统一五模式播控与快捷歌单切换**、**全平台收藏融合与按平台精准聚合漫游 2.0**、**离线内嵌 Folia 19 套动态歌词舞台与长按 WebGL 歌词分享卡片**、**Folia 车机免二次操作自动互联互控与蓝牙歌词独立开关**、**5.1/7.1 全景声主唱还原下混**、**48kHz K 歌录音棚与本地/在线 AI 分轨伴奏**、**专业升降调/变速无极补偿与 38 套音效 10 段 EQ**、**多平台原生高清 MV 全幅影院（按需开启）**、**高潮定位与高潮速听连播**、**双引擎听歌识曲与本机离线音乐扫描**、**Metal 水波纹切歌与全端自定义壁纸**、**锁屏控制/灵动岛与 iOS 16+ 120Hz 桌面小组件**、**车载蓝牙系统音量真同步/打断恢复、驾驶模式与 CarPlay 单击切模式**、**平台云端双向同步队列**、**听歌报告 v2（日维度/专辑榜/跨源去重/CSV 与 JSON v2 备份）**、**音乐库显示管理、列表直点红星取消喜欢、歌曲过渡快捷切换与音质体积悬浮栏**、**自定义播放页功能栏与 3 套底栏样式**、**设置精准搜索**、**`.codabackup` 免重登本地同步备份**、**跨端「一起听」同步房间**及**纯净原版省电模式与闪退一键上报**。

**v1.7.4 更新**：Apple 端大版本升级（macOS Build 147 / iOS & iPadOS Build 149 热修：修复竖屏歌词页滚动底栏闪烁撕裂与歌词穿透控件、拼音未上屏防误搜及 iPad 打开设置页黑屏）——**新增**跨平台音乐社交（常驻「用户」搜索/动态广场/个人主页/关注同步）、跨平台缓存与下载复用及批量「缓存转本地」、音源与歌词优选独立拖拽排序页、全站 A–Z 字母索引栏、歌手艺术字 Logo/简介/最新发布卡片、流程化 8 大分组设置页与播放页功能栏精简编辑器、iOS 控制中心与锁屏歌单快捷推荐卡片、动态封面蜂窝省流、汽水听歌时长与偏好双向同步，以及 macOS 桌面 4 项升级（桌面歌词锁定鼠标穿透、触控板微调进度/音量、独立全屏空间、自定义下载目录与迁移）。**修复与提速**：修复启动竞态死锁崩溃（#79）；Folia 动态歌词彻底修复方形封面横向溢出与上下黑边，恢复 100% 贴边全屏；专项优化 macOS 桌面卡顿（预编译正则、ASCII 快路径与缓存、网络状态去重、状态切片与目录分片恢复、切页提速至 `0.16s`）；修复 `AggregateRoamingService` 100% CPU 死循环、Safari 极简底栏遮挡与上滑误弹键盘、流媒体缓存 OOM 防护、手动切音质保护、短打断智能恢复、跨平台随机播放统一、歌词缓存策略及自定义字体状态隔离（#74）。

**v1.7.3 更新**：四端同号同步升级（Build 140），集中修复 11 项最新社区反馈——修复 iOS 16.4 Folia 动态歌词仅停留在切换后首句（#76，`syncClock` 播放态推进 + rAF/定时器兜底 + iOS 16 禁用异常 `OffscreenCanvas`）；重构逐字歌词字形独立渲染，解决英文字母 `y`/`v` 左上角提前剥离跳动（#68）；音质快捷悬浮窗改为向上展开并在控制栏收起时自动关闭（#69/#70）；完成全仓库 SF Symbols 审计补齐 iOS 16 图标回退（#72）；修复自定义字体导入无反应（#74）；修复 iOS 16 播放页下载误报与弹窗衔接丢弃、补齐侧载前台回退（#75）；Safari 极简底栏新增独立搜索放大镜按钮（#77）；修复「多选歌曲下载…」点不动并恢复歌单多选批量删歌/收藏/下载（#78）；美化小组件切歌按钮并为暂停态补齐底部播控栏（#71/#73）。

**v1.7.1 更新**：合入 **Folia 车机免二次操作自动互联与双向互控**、**蓝牙设备显示歌词独立开关（关闭自动清残留）**与 **5.1 全景声主唱还原下混**；并集中修复 16 项社区反馈——将 `CodaWidget` 最低版本降至 iOS 16.0（#54）；修复 iOS 16.4 Folia 歌词卡一句（#64）；修复 iOS 16 菜单下载与复制链接闪退（#67）；修复微信拍照发送后不自动续播（#61）；Cover Flow 默认滑动不自动切歌并补开关（#66）；修复浅色主题状态栏不变色（#65）；优化歌词滑动防误触（#63）与 Safari 极简胶囊底栏灵敏度（#62）；修复首页精选小方块模式滑动跳动（#59）；修复汽水封面签名与缺失兜底（#56）；修复音乐库隐藏歌单/播客失效并新增 `...` 显示管理（#52/#53）；支持歌单内直点红星取消喜欢（#60）；新增播放页歌曲过渡快捷切换（#58）与带体积估算的音质悬浮栏（#55）；汽水听歌时长宿主动态就绪（#57，诚实提示上游接口限制）。

**v1.7.0 更新**：默认开启真实 iOS 系统音量同步（消除车载蓝牙/按键不同步）与语音/导航/电话打断后 5 步重连恢复，固定音量车机诚实提示外设控音；驾驶模式与 CarPlay 改为单击直切 5 种播放模式（去弹窗）；新增平台云端双向同步离线补传队列（网易云原生兜底，QQ/Spotify 诚实降级）；听歌报告升级 v2（今日维度/专辑榜/10s 跨源去重/BOM CSV/JSON v2）；修复 TrollStore 小组件与灵动岛 `group.wow.caicai.coda` 内嵌权限、iOS 16 折叠/播客刷新/识曲图标/三点菜单/设置页快捷中心，并新增竖屏歌词「显示控制栏」胶囊、隐藏歌单/播客与大封面切歌词开关。

**v1.6.3 改进**：音源优选页常驻展示已启用的 `foreignSongs` 插件供流源（如 Apple Music 换区版等纯供流插件），切歌/切回/重启后不再消失，区块标题直接显示平台名不再误标「未登录」。

**v1.6.2 修复**：修复 iPhone / iPad 在歌曲列表长按或点击 `...` →「播放 MV」时触发 `SIGTRAP` 闪退的问题（#42、#36），精简移除内置 AI 助手及相关配置，并增强 POSIX 信号崩溃堆栈采集与 iOS Commit 信息上报。

**v1.6.1 紧急修复**：修复公开版在常规社区插件下 MV 无法播放的问题（内置原生多平台 MV 兜底解析，无需更换插件，开开关即可直接播放）；修复 Spotify / Apple Music 繁体中文歌名与歌手名、双语斜杠标题（如《最伟大的作品 / Greatest Works of Art》）与英文歌手别名匹配失败的问题；补齐 iPhone 竖屏 MV 错误提示与播放流自动切源兜底。

**v1.6.0 新增**：设置页全面重构与精准搜索、全端原生自定义壁纸、iPhone/iPad 小中大号 120Hz 桌面小组件、统一五模式播控与按平台精准漫游、听歌报告全部/本机/云端三维度、`.codabackup` 免重登本地备份、跨端「一起听」房间、闪退一键上报与三档自动播放策略。

## 界面预览

<p align="center">
  <img src="docs/assets/hero-mac.jpg" width="100%" alt="Coda 7obu 增强版 macOS 主界面">
</p>

<table width="100%">
<tr>
<td width="50%" align="center"><img src="docs/assets/hero-ios-1.jpg" width="260" alt="动态歌词界面"></td>
<td width="50%" align="center"><img src="docs/assets/hero-ios-2.jpg" width="260" alt="K 歌与播放控制界面"></td>
</tr>
</table>

<p align="center">
  <a href="https://github.com/91vrvd/Coda/releases/tag/v1.5.0">
    <img src="docs/assets/promo-v150-poster.jpg" width="72%" alt="观看 v1.5.0 功能宣传片（跳转 Release 页面）">
  </a><br>
  <sub>点击封面观看 v1.5.0 功能宣传片（28s · Mac & iPhone 双端实机画面）</sub>
</p>

## 核心功能

- **简洁五模式播控与快捷歌单切换**：顺序、列表循环、单曲循环、随机、漫游五模式合一，轻点切换、长按选单，支持一键切回经典布局。
- **按平台精准的音乐漫游与全平台收藏**：单平台听歌自动播放该平台私人推荐，全平台收藏歌单自动开启跨平台聚合漫游 2.0，避开重复与跳过曲目。
- **Folia 动态歌词、K 歌与专业调音**：内置 19 套离线动态歌词舞台、48kHz K 歌录音棚与 AI 分轨伴奏、升降调/变速无极补偿及 38 套音效 10 段 EQ。
- **锁屏控制、桌面小组件与车载生态**：透明锁屏卡片快捷切模式、清爽灵动岛、iPhone/iPad 小中大号 120Hz 小组件、智能车载蓝牙分级与 CarPlay 实时歌词。
- **本地同步与免重登备份**：导出导入 `.codabackup` 或本地文件夹，换机重装一键恢复账号、设置、歌单、听歌记录与自定义壁纸。
- **三维度报告与跨端一起听**：分开查看全部 / 本机 / 云端听歌时长；支持局域网与远程房间和朋友同步听歌，可与 Windows / Android 端互通。

<sub>合规声明：本公开版不包含任何内置第三方插件、音源脚本或硬编码密钥。平台能力由用户自行安装的插件提供。</sub>

## 系统要求

| 平台 | 最低要求 |
| --- | --- |
| iPhone / iPad | iOS / iPadOS 16+ |
| macOS | macOS 15+（Apple Silicon / Intel 通用） |

## 文档

- [全量功能与画廊](docs/FEATURES.md) — 完整功能清单、历史截图与全部细节
- [安装与构建指南](docs/INSTALL.md) — Apple 端安装、AltStore 源、免重登迁移与源码编译
- [常见问题（FAQ）](docs/FAQ.md) — 插件说明、小组件排查与闪退反馈
- [更新日志](CHANGELOG.md) — 历次版本改动记录
- [Windows / Android 独立仓库](https://github.com/91vrvd/Coda-CrossPlatform) — Windows 10/11 与 Android 8.0+ 跨平台版本

---

<p align="center">
  <a href="LICENSE">AGPL-3.0</a> ·
  致谢 <a href="https://github.com/Wow-CaiCai/Coda">Wow-CaiCai/Coda</a> ·
  <a href="https://github.com/91vrvd/Coda-CrossPlatform">Windows / Android 仓库</a> ·
  <a href="https://github.com/91vrvd/Coda/issues">问题反馈</a> ·
  <a href="https://ifdian.net/a/91vrvd">爱发电赞助</a>
</p>
