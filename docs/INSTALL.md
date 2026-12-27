# 安装与构建指南（Coda 7obu 增强版）

> 语言切换：**中文** · [English](INSTALL_EN.md) ｜ [返回主页](../README.md)

## iPhone / iPad（iOS 16+）

1. 在 [全平台下载区](../README.md#下载) 下载最新 `Coda-*-iOS.ipa`（未签名安装包，已内置 `CodaWidget` 小 / 中 / 大号桌面小组件）。
2. 使用 AltStore / SideStore / TrollStore 或常用侧载签名工具安装：
   - **签名时请勿开启「移除 embedded / Remove extensions」**，否则会丢失桌面小组件。
   - 若工具修改了主应用 Bundle ID，请同步修改小组件的 Bundle ID。
3. **自动更新源（AltStore / SideStore）**：添加以下源地址即可在手机上直接检查更新：
   ```text
   https://raw.githubusercontent.com/91vrvd/Coda/main/altstore.json
   ```

## macOS（macOS 15+，Apple Silicon + Intel 通用双架构）

1. 下载最新 `Coda-*-macOS-Universal.zip` 并解压。
2. 将 `Coda.app` 拖入「应用程序（Applications）」目录。
3. 首次打开若系统提示“无法验证开发者”，请到「系统设置 › 隐私与安全性」点击「仍要打开」，或在终端执行：
   ```bash
   xattr -cr /Applications/Coda.app
   ```

## Windows（Windows 10/11 x64）

- **安装版（Setup.exe）**：双击按向导安装，支持桌面快捷方式与自动覆盖升级。
- **便携版（Portable.exe）**：免安装直接双击运行。
- 首次运行若弹出 SmartScreen 提示，点击「更多信息 › 仍要运行」。

## Android（Android 8.0+）

1. 下载最新 `*.apk` 文件。
2. 在手机上允许安装来源后直接安装；同包名可直接覆盖升级，保留原有设置与歌单。

## 首次使用与本地免重登迁移

- 本公开版**不内置任何第三方音乐平台插件或自定义音源脚本**，请在「设置 › 插件」自行安装需要的合规插件。
- 换机或重装时，可在「设置 › 本地同步」一键导出 / 导入 `.codabackup` 备份文件，恢复账号登录态、设置、歌单、听歌记录与自定义壁纸。

## 从源码构建（Apple 端）

```bash
git clone https://github.com/91vrvd/Coda.git
cd Coda

# 运行单元测试
swift test

# 构建 macOS Release 应用（输出到 .build/app/Coda.app）
Scripts/build-app.sh release

# 构建 iOS 应用（需安装 Xcode）
open ios/CodaIOS.xcodeproj
```

## 从源码构建（Windows / Android）

请前往配套仓库 [91vrvd/Coda-CrossPlatform](https://github.com/91vrvd/Coda-CrossPlatform) 查看 Node.js / Electron / Capacitor 构建说明。
