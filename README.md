<p align="center">
  <img src="docs/assets/icon.png" width="128" alt="Coda 图标">
</p>

<h1 align="center">Coda 7obu 增强版 · Coda 7obu Enhanced</h1>

<h3 align="center">好的音乐，没有“围墙” · 全场景专业听歌、动态歌词、K 歌与高潮速听增强版（91vrvd Fork）</h3>

<p align="center">
  <b>中文</b> · <a href="README_EN.md">English</a> · <a href="CHANGELOG.md">更新日志 (中文)</a> · <a href="CHANGELOG_EN.md">Changelog (EN)</a>
</p>

<p align="center">
  面向 Mac、iPhone 与 iPad 的原生 SwiftUI 音乐客户端（macOS 15+ · iOS / iPadOS 16+ · GNU AGPL-3.0 开源免费）
</p>

<p align="center">
  基于上游开源项目 <a href="https://github.com/Wow-CaiCai/Coda"><b>Wow-CaiCai/Coda</b></a> 复刻并持续深度二次开发 · 维护者：<a href="https://github.com/91vrvd"><b>91vrvd</b></a><br>
  离线融合 <a href="https://github.com/chthollyphile/folia-major"><b>chthollyphile/folia-major</b></a> 原版 19 套动态歌词舞台（AGPL-3.0）
</p>

> **合规声明（重要）**
> 本公开仓库及 Releases 发布的 macOS / iOS 安装包均遵循与原版 Coda 一致的最高合规标准：**不含任何内置自定义音源脚本、不含任何内置第三方平台插件（`.codaplugin`）、不含任何预设第三方音源或插件仓库地址**，且代码库中无任何硬编码凭据与隐私数据。安装完成后，请根据个人需要通过「设置 → 插件 / 自定义源管理」自行导入合法来源。

<p align="center">
  <img src="docs/assets/screenshots/mac/player.png" width="88%" alt="Mac 正在播放：同步歌词与流动背景">
</p>

<p align="center">
  <img src="docs/assets/screenshots/ios/bigcover-1.png" width="19%" alt="正在播放：果实">
  <img src="docs/assets/screenshots/ios/bigcover-2.png" width="19%" alt="正在播放：WILDFLOWER">
  <img src="docs/assets/screenshots/ios/bigcover-4.png" width="19%" alt="正在播放：海浪">
  <img src="docs/assets/screenshots/ios/bigcover-6.png" width="19%" alt="正在播放：阿司匹林">
  <img src="docs/assets/screenshots/ios/bigcover-11.png" width="19%" alt="正在播放：Havana">
</p>

---

## 目录

- [一、91vrvd 二次开发核心升级与全量功能清单（附入口与用法）](#一91vrvd-二次开发核心升级与全量功能清单附入口与用法)
  - [1. 专业音乐音效、调音引擎与音频底层深度修复](#1-专业音乐音效调音引擎与音频底层深度修复)
  - [2. 歌曲伴奏、可选本地 AI 分轨与全重构 K 歌录音棚](#2-歌曲伴奏可选本地-ai-分轨与全重构-k-歌录音棚)
  - [3. Folia 19 套沉浸式动态歌词舞台、大屏投屏、自定义字体与分享卡片](#3-folia-19-套沉浸式动态歌词舞台大屏投屏自定义字体与分享卡片)
  - [4. 音乐高潮节点 & 高潮速听连播模式](#4-音乐高潮节点--高潮速听连播模式)
  - [5. 全平台收藏歌单（同步跟随）、播客、识曲与歌单体验升级](#5-全平台收藏歌单同步跟随播客识曲与歌单体验升级)
  - [6. 车载驾驶模式、蓝牙歌词同步、CarPlay、锁屏与灵动岛深度修复](#6-车载驾驶模式蓝牙歌词同步carplay锁屏与灵动岛深度修复)
  - [7. 极简交互、轻量省电、运行日志与双端稳定性重构](#7-极简交互轻量省电运行日志与双端稳定性重构)
- [二、原生设计语言与多端画廊（继承自原版 Coda）](#二原生设计语言与多端画廊继承自原版-coda)
- [三、下载、安装与首次启动指南](#三下载安装与首次启动指南)
- [四、从源码自行构建](#四从源码自行构建)
- [五、迭代版本历史](#五迭代版本历史)
- [六、致谢与开源协议（AGPL-3.0）](#六致谢与开源协议agpl-30)

---

## 一、91vrvd 二次开发核心升级与全量功能清单（附入口与用法）

本分支在完整保留原版 [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) 极简原生体验、Cover Flow、封面取色流动背景、AutoMix、AMLL TTML 逐字歌词与 iCloud 同步的基础上，历经 `v0.1.4 → v0.1.5 → v0.1.6 → v0.1.7 Studio` 持续高强度迭代打磨，新增并深度修复了以下 **28+ 项真实可用、无占位空壳** 的功能与底层问题：

### 1. 专业音乐音效、调音引擎与音频底层深度修复

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **38 套内置专业音效预设 + 10 段均衡器** | 内置人声增强、重低音、空间环绕、3D/8D、音乐厅、录音室、演唱会、影院、苹果母带 Hi-Fi、哈曼 2019 及针对 iPhone / MacBook / AirPods 的专属声学校准；支持 10 段 EQ 精细调节、防爆音动态保护与自定义预设保存。全部本地 DSP 零联网运行，关闭音效时走原声直通零损耗。 | 播放页「`···` → 音效与专业调节」或「设置 → 专业音效、AI 分轨与 K 歌」 |
| **专业变调 / 变速 + 变速无极补偿（0%～100%）** | 支持按半音精准升降调（变调不变速）、精细音分微调（含 432 Hz 预设）、多档位播放速度调节（含 BPM 目标节奏计算）、人声音色/共振峰调节、左右声道平衡、立体声宽度、单曲参数记忆、AB 段落循环与节拍器。<br>**独家增强**：完整接入 `AVAudioUnitVarispeed` **0%～100% 变速无极补偿滑块**（0% 严守原速，100% 全程无相位声码器失真变调，中间任意比例平滑联动且总音高精确守恒），同步校正歌词/Folia/锁屏时钟速率。 | 播放页「音效与专业调节 → 专业调节」；车载驾驶模式主界面同步提供滑动升降调与常用倍速快捷按钮 |
| **音频底层深度修复（全版本 iOS 16–27 & macOS）** | ① 彻底根治部分 iOS 17+ 机型直通播放或非混响预设「进度条走但完全无声」的硬伤；<br>② 彻底消除音质发干发扁（`AUPeakLimiter` `PreGain` 归零、移除双重限幅叠加与 iOS AutoMix 隐藏压缩器）；<br>③ 提升 `AVAudioUnitTimePitch.overlap`（iOS 24 / macOS 32）根治降调金属电音；<br>④ 修复 AutoMix 切歌覆盖用户速度、轻量省电模式误屏蔽手动调音以及速度标签显示误差。 | 开箱自动生效，零配置 |

### 2. 歌曲伴奏、可选本地 AI 分轨与全重构 K 歌录音棚

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **在线伴奏匹配 + 原曲同步歌词继承** | 不下载任何模型即可搜索并播放当前歌曲的纯伴奏版本，自动继承原曲精准同步歌词，彻底解决伴奏无歌词或节奏对不上的问题。 | 播放页「音效与专业调节 → 伴奏与分轨」 |
| **可选本地 AI 人声分离与多轨混音** | 独立可选模块，默认不强制下载或加载任何模型；按需展示模型大小、性能与适用设备，支持离线分轨、下载/删除/缓存管理，以及原唱 / 纯伴奏 / 纯人声 / 跟唱独立音量调节。 | 「设置 → 专业音效、AI 分轨与 K 歌 → 本地 AI 模型管理」 |
| **全重构 K 歌录音棚** | 参考唱吧 / 全民 K 歌核心体验重构底层：统一 48 kHz PCM 预准备与 `AVAudioEngine` 原生管线，支持开唱倒计时、暂停/继续/重唱、原唱/伴奏/跟唱无串音切换、防录进原唱、实时耳返、人声混响/降噪、vDSP 自动录音延迟对齐校准；人声与伴奏分轨持久化存储，录完可自由拖动进度条回听（歌词独立隔离不与当前播放歌曲串台）、调混音比例并本地导出作品。 | 播放页「`···` → K 歌」或音效面板右下角「K 歌」按钮 |

### 3. Folia 19 套沉浸式动态歌词舞台、大屏投屏、自定义字体与分享卡片

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **离线内嵌原版 `folia-major` 19 套舞台 + 6 套背景** | 完整离线内置 [chthollyphile/folia-major](https://github.com/chthollyphile/folia-major) v0.8.4 渲染器（镜台 3D、商籁、凝彩、绘光、花火、町景、雾笺、隐喻、经典、时计、游丝、星图、雨夜、回环、群唱、调谐等 **19 套视觉舞台** + 隐现 / 通用 / 莫奈 / 漫游 / 晴空 / 透明 **6 套背景**），零黑框全屏无缝融合；支持常规半透明底栏与「全屏沉浸」（一键立即隐藏全部控件，唤出后可自定义 3～120 秒自动再隐，默认 15 秒）；默认关闭更省电，内含 GPU 降热（停用冗余底层动画、iOS DPR 限制与热状态自适应帧率）及防切背景/失焦卡死修复。 | 播放页底栏「`✨` Folia」按钮，或「设置 → 外观与交互 / 通用与交互」 |
| **Folia 纯净画面投屏 & 电视独立 16:9 第二屏** | 支持 **Apple 隔空投屏视频镜像**（iOS 连上电视/外接屏自动在电视独立渲染 16:9 纯净全屏 Folia 舞台，手机端保持自由操作；macOS 支持一键直投外接显示器全屏窗口）+ **局域网扫码 / 网址实时 SSE 投屏**（支持附近 SSDP/Bonjour 设备发现、真实连接状态判断不误报「投屏中」、空闲 90 秒自动停服省电）。 | Folia 动态歌词右上角「投屏」按钮 |
| **歌词自定义字体导入** | 支持从本地导入 `.ttf / .otf / .ttc` 字体文件，安全复制到 App 持久化目录并通过 CoreText 动态注册加载；支持字体列表管理、实时预览、自由切换与一键恢复系统默认，重启依然生效。 | 「设置 → 外观与交互 / 通用与交互 → 歌词自定义字体」 |
| **长按多选歌词 → Folia 实时 WebGL 高清分享卡片** | 在歌词界面长按任意一行即可自由勾选多句歌词，直接基于 19 套 Folia 实时 WebGL 舞台原画渲染高清分享图；支持放大预览、自定义右侧署名（默认 `91vrvd`，可修改/留空），底部固定标注 **`GitHub:91vrvd`**；彻底修复退键盘、iPhone 预览溢出压字及关闭窗口 `SIGABRT` 崩溃。 | 播放页歌词界面长按任意歌词 |
| **听歌报告融合升级** | 以官方 0.1.7 听歌报告为主体，整合听歌时长统计独立开关（关闭更省电）、常听歌曲与常听歌手支持点击直达、导出长图支持自定义署名（默认 `91vrvd`）与底部固定 **`GitHub:91vrvd`** 水印。 | 「音乐库 → 听歌报告」 |

### 4. 音乐高潮节点 & 高潮速听连播模式

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **3 层零空转「音乐高潮节点」一键直达** | 优先拉取网易云官方毫秒级副歌时间戳，全平台（QQ / 酷狗 / 汽水 / Spotify 等）自动离线检测歌词重复副歌并精准回溯至副歌首句，纯音乐自动回落黄金比例；进度条高亮显示高潮区间与发光起跳点，轻点 🔥 立刻直达高潮。 | 普通播放页底栏 🔥、Folia 底栏 🔥、车载驾驶模式大尺寸盲操高潮条 |
| **高潮速听连播模式（自定义时长 + 推荐自动连播）** | 开启后，切歌或听推荐时自动直达歌曲高潮，按自定义时长（快捷 **15 秒 / 30 秒 / 45 秒 / 1 分钟 / 90 秒**，支持 **10～180 秒** 滑块与 ±5 秒微调，默认 30 秒）倒计时播放，播满自动切到下一首歌的高潮继续无缝连播（含 iOS 后台切歌保活、暂停/关闭零空转定时器）。支持选择生效范围（「全部播放生效」或「仅推荐与探索生效」）；听中某首歌时拖离高潮段或点「本首听完整版」，本首完整播完、下一首继续高潮速听。 | ①「设置 → 全平台歌单与高潮速听」；<br>② 推荐页「专属精选推荐」右侧一键 `🔥 高潮速听` 胶囊；<br>③ **手机长按 / 电脑右键任意 🔥 火苗** 弹出原生快捷菜单（开关连播 / 本首听完整版 / 快捷切时长） |

### 5. 全平台收藏歌单（同步跟随）、播客、识曲与歌单体验升级

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **全平台收藏歌单（同步跟随）** | 自动将所有已登录平台的「我喜欢的音乐」融合成一张完整的统一歌单，并在切号、歌单刷新或点红心/取消红心时实时自动同步跟随；支持在设置页或歌单内「管理歌单」按平台自由勾选/取消勾选任意歌单融入、跨平台同名同歌手智能去重（自动保留 Live/Remix 独立版本）、3 种混排方式（各平台穿插 / 按平台顺序 / 按歌名）、按平台筛选、歌单内搜索与无凭据本地缓存（冷启动秒开）。 | macOS / iOS「音乐库」顶部置顶 2×2 封面拼贴卡片；「设置 → 全平台歌单与高潮速听」 |
| **听歌识曲（麦克风 + 本机系统音频内录）** | 重构抗混叠重采样、多声道混音与 iOS 蓝牙音频会话恢复，支持外放/哼唱与本机内录识曲，搜索栏右侧常驻一键识曲入口。 | 搜索页搜索框右侧听歌识曲图标 |
| **搜索历史记录 & 查看相似音乐（原地试听）** | 搜索页自动持久化记录历史（自动去重合并、按最近时间排序、支持单条删除与一键清空）；播放页「查看相似音乐」支持原地点击试听不跳出歌词页、一键全部加入待播清单及返回上次查询列表。 | 搜索页默认态；播放页「`···` → 查看相似音乐」 |
| **网易云播客 & 点喜欢直达歌曲原平台** | 登录网易云后读取并展示个人订阅的网易云播客；开启「点喜欢默认收藏到歌曲所属平台歌单」后，点红心自动存入该歌曲原所属平台的「我喜欢的音乐」。 | 「音乐库」网易云播客入口；「设置 → 外观与交互 / 通用与交互」 |
| **音乐库效率增强与统一下载修复** | 多平台歌单支持一键展开/收起、长按拖动自定义平台展示顺序、无凭据歌单本地缓存（消除冷启动慢一拍）、歌单内一键定位当前播放歌曲、修复异常下载并支持统一输出 MP3 格式。 | 「音乐库」与歌单页面 |

### 6. 车载驾驶模式、蓝牙歌词同步、CarPlay、锁屏与灵动岛深度修复

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **车载驾驶模式（盲操大按钮）** | 蓝牙连车自动唤起（可开关），大尺寸播控上移、可折叠专业音效/升降调/倍速控制、抽屉式播放列表、大尺寸一键直达高潮与连播按钮，行车单手盲操更安全。 | 播放页底栏「`🚗` 汽车图标」或「设置 → 车载蓝牙、锁屏歌词与统计」 |
| **车载蓝牙歌词同步校准 & Apple CarPlay 适配** | 修复连接车机蓝牙不显示歌名、无法切歌、播完一首停播及车机歌词延迟数秒的问题；新增车载蓝牙歌词显示与提前量/同步偏移微调，完善 Apple CarPlay 列表/播控与连接动态歌词提醒。 | 「设置 → 车载蓝牙、锁屏歌词与统计」 |
| **锁屏 / 控制中心 / 灵动岛深度治理** | 兼容 LiveContainer 环境恢复锁屏与控制中心播控；修复锁屏歌曲出错卡死不自动切下一首；彻底解决灵动岛封面频繁闪烁刷新并拆分「锁屏歌词」与「封面歌词」独立开关；支持长按灵动岛悬浮播控与歌词；默认开启「与其他应用智能切换共存」（刷完短视频或微信语音后自动恢复锁屏与灵动岛播控）。 | 「设置 → 车载蓝牙、锁屏歌词与统计」&「通用与交互」 |

### 7. 极简交互、轻量省电、运行日志与双端稳定性重构

| 功能模块 | 功能说明与亮点 | 入口与使用方法 |
| :--- | :--- | :--- |
| **Safari 风格极简胶囊底栏 & 双指长按快捷面板** | 竖屏底栏收成极简胶囊（左推荐、右音乐库、中间上划探索、左右滑动切歌，修复键盘弹出点空白处自动收起）；任意界面双指长按或设置页左上角打开快捷控制面板。 | 「设置 → 通用与交互 → Safari 风格极简胶囊底栏」 |
| **专属精选推荐小方块模式 & 长按拖动排序** | 推荐页大卡片支持切换紧凑小方块网格，长按卡片可自由拖动自定义先后顺序。 | 「设置 → 外观与交互 / 通用与交互」& 推荐页长按卡片 |
| **歌词播放页自动全屏时间可调（iOS）** | 解除原版写死 3 秒就自动收起底栏进全屏的限制，默认拉长至 **15 秒**，支持自由选择 `3 / 5 / 10 / 15 / 20 / 30 / 45 / 60 秒` 或 `永不自动全屏`。 | iOS「设置 → 通用与交互 → 歌词播放页自动全屏时间」 |
| **应用内音量滑块 & 自定义睡眠定时** | 支持在 App 内显示/调节音量及系统音量联动；睡眠定时支持按分钟倒计时、指定时刻或播完本曲自动停止。 | 播放页音量条与睡眠定时菜单；「设置 → 车载蓝牙、锁屏歌词与统计」 |
| **性能与轻量省电模式 + 运行日志** | 一键关闭动态封面、Folia 舞台、频谱 FFT 与高耗渲染，降低发热与电量消耗；提供防崩溃的「运行日志」查看与导出，方便排查播放与网络问题；消除 macOS 每次启动弹钥匙串密码提示；修复浅色/深色模式弹窗对比度与 MacBook 分栏歌词阈值。 | 「设置 → 性能与轻量省电」&「运行日志」 |

---

## 二、原生设计语言与多端画廊（继承自原版 Coda）

本版本严格延续原版 [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) 的原生 SwiftUI 视觉语言，所有进阶功能均按需收纳在合理的二级入口或弹出面板中，日常打开依然简洁、轻快、流畅：

<p align="center">
  <img src="docs/assets/screenshots/ios/coverflow-library.png" width="48%" alt="封面流：音乐库">
  <img src="docs/assets/screenshots/ios/coverflow-songs.png" width="48%" alt="封面流：歌单中的歌曲">
</p>
<p align="center"><sub>横屏 Cover Flow</sub></p>

<p align="center">
  <img src="docs/assets/screenshots/ios/lyrics-6.png" width="23%" alt="逐字歌词">
  <img src="docs/assets/screenshots/ios/lyrics-7.png" width="23%" alt="逐字歌词">
  <img src="docs/assets/screenshots/ios/lyrics-4.png" width="23%" alt="逐字歌词">
  <img src="docs/assets/screenshots/ios/comments.png" width="23%" alt="歌曲评论">
</p>
<p align="center"><sub>逐字同步歌词 · 翻译与注音 · 评论</sub></p>

<p align="center">
  <img src="docs/assets/screenshots/mac/home.png" width="48%" alt="Mac 推荐页">
  <img src="docs/assets/screenshots/mac/lyrics.png" width="48%" alt="Mac 正在播放与同步歌词">
</p>
<p align="center"><sub>macOS 原生桌面体验</sub></p>

---

## 三、下载、安装与首次启动指南

前往本仓库 **[Releases](https://github.com/91vrvd/Coda/releases)** 下载对应平台的合规发布包：

### macOS（Apple Silicon / Intel，macOS 15+）
1. 下载 `Coda-0.1.7-Studio-Public-macOS.zip` 并解压，将 `Coda.app` 拖入「应用程序（`/Applications`）」文件夹。
2. 由于开源版本采用本地 ad-hoc 签名、未经 Apple 公证，首次打开若系统提示「无法验证开发者」或「已损坏」，请在终端执行一次以下命令解除隔离标记即可正常打开：
   ```bash
   xattr -cr /Applications/Coda.app
   ```
   或在「系统设置 → 隐私与安全性」中点击「仍要打开」。

### iOS / iPadOS（iOS 16+）
1. 下载未签名的 `Coda-0.1.7-Studio-Public-iOS.ipa`。
2. 使用 **AltStore / SideStore / TrollStore / LiveContainer** 等合规自签工具安装到你的设备。

### 首次使用提示
- **合规纯净包**：安装后默认不内置任何第三方平台插件或自定义音源。请前往 **「设置 → 插件」** 或 **「设置 → 自定义源管理」** 按需导入你自己的合法来源，或直接播放本地离线音频。
- **快捷小技巧**：在播放页轻点底部 **🔥 火苗** 可一键直达高潮；**手机长按 / 电脑右键 🔥 火苗** 可直接弹出高潮速听连播菜单（一键开关、本首听完整版、快选 15s/30s/45s/1分钟/90s）。

---

## 四、从源码自行构建

```bash
# 1. 克隆仓库
git clone https://github.com/91vrvd/Coda.git
cd Coda

# 2. 运行单元测试
swift test --skip LyricsSynchronizationTests
swift test --filter LyricsSynchronizationTests
./Scripts/test-streaming-playback.sh

# 3. 构建 macOS Release 应用（输出至 .build/app/Coda.app）
./Scripts/build-app.sh release

# 4. 构建 iOS Release 应用（需要 Xcode）
xcodebuild -project ios/CodaIOS.xcodeproj -scheme CodaIOS \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

---

## 五、迭代版本历史

完整的版本迭代历程（涵盖 `v0.1.4-Studio → v0.1.5-Studio → v0.1.6-Studio → v0.1.7-Studio` 每一轮功能升级与真机 Bug 根治记录）请查看：
- 中文更新日志：[CHANGELOG.md](CHANGELOG.md)
- English Changelog：[CHANGELOG_EN.md](CHANGELOG_EN.md)

---

## 六、致谢与开源协议（AGPL-3.0）

本项目严格遵循开源精神与原作者授权协议，向以下优秀开源项目致以诚挚感谢（完整版本、改动记录与许可全文见 [ThirdPartyNotices/README.md](ThirdPartyNotices/README.md)）：

| 开源仓库 | 在本项目中的作用 | 协议 |
| :--- | :--- | :--- |
| **[Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda)** | **直接上游原版项目**（原生 SwiftUI 架构、聚合视图、Cover Flow、插件体系等） | AGPL-3.0 |
| **[chthollyphile/folia-major](https://github.com/chthollyphile/folia-major)** | 离线内嵌原版 **19 套沉浸式动态歌词舞台与 6 套背景渲染器**（v0.8.4，详见 [Folia.md](ThirdPartyNotices/Folia.md)）及插件接口规范 | AGPL-3.0 |
| [missuo/kumone](https://github.com/missuo/kumone) | 上游派生来源 | LGPL-3.0 |
| [youshen2/MeloX](https://github.com/youshen2/MeloX) | 播放引擎、AutoMix、逐字歌词与滚动动效 | GPL-3.0-only |
| [mjhydri/BeatNet](https://github.com/mjhydri/BeatNet) | AutoMix 节拍分析模型（经 MeloX 转为 Core ML） | CC BY 4.0 |
| [dimitris-c/AudioStreaming](https://github.com/dimitris-c/AudioStreaming) | 底层流式音频播放管线 | MIT |
| [amll-dev/amll-ttml-db](https://github.com/amll-dev/amll-ttml-db) | AMLL TTML 逐字歌词（运行时按需获取） | CC0-1.0 |
| [WXRIW/Lyricify-Lyrics-Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper) | 多源歌词匹配与 KRC 解码 | Apache-2.0 |
| [sodahub-org/libresoda](https://github.com/sodahub-org/libresoda) · [Mintcolour/bodian-music-api](https://github.com/Mintcolour/bodian-music-api) | 音频/歌词格式解码 | AGPL-3.0 |
| [XIaodou0416/Beans-Music](https://github.com/XIaodou0416/Beans-Music) · [lucide-icons/lucide](https://github.com/lucide-icons/lucide) · [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) | 数据模型、界面图标与桌面组件 | MIT / ISC |

本仓库整体以 **[GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE)** 开源发布（改编自 GPL-3.0 的文件保留原许可证，详见 [COPYING](COPYING)）。二次开发维护者：**[91vrvd](https://github.com/91vrvd)**。内容版权归原权利人所有，本项目仅供技术学习与个人本地播放体验研究使用。
