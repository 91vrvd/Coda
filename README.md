<div align="center">

<img src="docs/assets/icon.png" width="88" height="88" alt="Coda 7obu 增强版图标">

# Coda 7obu 增强版

原生多平台音乐客户端，覆盖 iPhone / iPad、macOS、Windows 与 Android。

基于 [Wow-CaiCai/Coda](https://github.com/Wow-CaiCai/Coda) 的开源增强版（AGPL-3.0）· 四端同号同步维护

**中文** | [English](README_EN.md)

[![AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue?style=flat-square)](LICENSE)
[![Platforms](https://img.shields.io/badge/Platform-iOS_%7C_macOS_%7C_Win_%7C_Android-black?style=flat-square)](#下载)

</div>

---

## 下载

<!-- DOWNLOADS:START -->
**最新版本：v1.6.0 · 全平台**

<table>
<tr>
<td width="50%" valign="top">
<b>iPhone / iPad</b><br>
iOS 16+ · 含桌面小组件<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.6.0/Coda-1.6.0-iOS.ipa"><b>下载 IPA</b></a> · <a href="https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json">AltStore 源</a>
</td>
<td width="50%" valign="top">
<b>macOS</b><br>
macOS 15+ · Apple 芯片与 Intel 通用<br>
<a href="https://github.com/91vrvd/Coda/releases/download/v1.6.0/Coda-1.6.0-macOS-Universal.zip"><b>下载 Universal ZIP</b></a>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>Windows</b><br>
Windows 10 / 11 x64<br>
<a href="https://github.com/91vrvd/Coda-CrossPlatform/releases/download/v1.6.0/Coda-Studio-1.6.0-win-x64-Setup.exe"><b>安装版</b></a> · <a href="https://github.com/91vrvd/Coda-CrossPlatform/releases/download/v1.6.0/Coda-Studio-1.6.0-win-x64-Portable.exe"><b>便携版</b></a>
</td>
<td width="50%" valign="top">
<b>Android</b><br>
Android 8.0+<br>
<a href="https://github.com/91vrvd/Coda-CrossPlatform/releases/download/v1.6.0/Coda-Studio-1.6.0-android.apk"><b>下载 APK</b></a>
</td>
</tr>
</table>

<sub>累计下载 2,075 · iOS 1,916 · macOS 136 · Windows 8 · Android 15 · 每日更新</sub>
<!-- DOWNLOADS:END -->

<sub>iOS 安装提醒：侧载签名时请勿开启「移除 embedded」，改主 Bundle ID 请同步修改小组件 ID。详见 [安装指南](docs/INSTALL.md)。</sub>

## 界面预览

<p align="center">
  <img src="docs/assets/hero-mac.jpg" width="100%" alt="Coda 7obu 增强版 macOS 主界面">
</p>

<table>
<tr>
<td width="50%" align="center"><img src="docs/assets/hero-ios-1.jpg" width="260" alt="动态歌词界面"></td>
<td width="50%" align="center"><img src="docs/assets/hero-ios-2.jpg" width="260" alt="K 歌与播放控制界面"></td>
</tr>
</table>

<p align="center">
  <a href="https://github.com/91vrvd/Coda/releases/tag/v1.5.0">
    <img src="docs/assets/promo-v150-poster.jpg" width="72%" alt="观看宣传演示视频（跳转 Release 页面）">
  </a>
</p>

## 核心功能

- **简洁五模式播控与快捷歌单切换**：顺序、列表循环、单曲循环、随机、漫游五模式合一，轻点切换、长按选单，支持一键切回经典布局。
- **按平台精准的音乐漫游**：单平台听歌自动播放该平台私人推荐，全平台收藏歌单自动开启跨平台混合漫游，避开重复与跳过曲目。
- **锁屏控制与桌面小组件**：透明锁屏卡片左侧快捷切模式、清爽默认灵动岛、iPhone / iPad 小中大号小组件与 120Hz 丝滑刷新。
- **本地同步与一键备份免重登**：导出导入 `.codabackup` 或本地文件夹，换机重装一键恢复账号、设置、歌单、听歌记录与自定义壁纸。
- **7obuAI助手与设置搜索**：常见功能离线秒答、免费额度在线问答（支持填入自有 Key），附一键直达设置入口与精准开关搜索。
- **听歌报告三维度与跨端一起听**：分开查看全部 / 本机 / 云端听歌时长；支持局域网与远程房间和朋友同步听歌，互通 Windows / Android。

<sub>合规声明：本公开版不包含任何内置第三方插件、音源脚本或硬编码密钥。平台能力由用户自行安装的插件提供。</sub>

## 系统要求

| 平台 | 最低要求 |
| --- | --- |
| iPhone / iPad | iOS / iPadOS 16+ |
| macOS | macOS 15+（Apple Silicon / Intel） |
| Windows | Windows 10 / 11（64 位） |
| Android | Android 8.0+ |

## 文档

- [全量功能与画廊](docs/FEATURES.md) — 原版完整功能清单、历史截图与全部细节
- [安装与构建指南](docs/INSTALL.md) — 四端安装、AltStore 源、免重登迁移与源码编译
- [常见问题（FAQ）](docs/FAQ.md) — 插件说明、小组件排查、AI 助手与闪退反馈
- [更新日志](CHANGELOG.md) — 历次版本改动记录
- [Windows / Android 配套源码仓](https://github.com/91vrvd/Coda-CrossPlatform)

---

<p align="center">
  <a href="LICENSE">AGPL-3.0</a> ·
  致谢 <a href="https://github.com/Wow-CaiCai/Coda">Wow-CaiCai/Coda</a> ·
  <a href="https://github.com/91vrvd/Coda/issues">问题反馈</a> ·
  <a href="https://ifdian.net/a/91vrvd">爱发电赞助</a>
</p>
