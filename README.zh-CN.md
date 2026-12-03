# MiniDisplay

[English](README.md) | 简体中文

一款极简、轻量的原生 macOS 菜单栏显示器控制工具（约 2.5 MB，支持 Apple Silicon），用于快速调节亮度、音量、分辨率、HiDPI、刷新率与外接显示器 DDC/CI 输入源。

## 功能特性

- **亮度调节**：内置/Apple 显示器走原生 `DisplayServices`，外接显示器走硬件 DDC/CI（`VCP 0x10`，内置 `0x37` / `0xB7` MCDP HDMI 转接芯片自动回退），无硬件控制时自动回落 Gamma 软件调光。
- **音量与静音**：自动探测默认输出设备是否支持 CoreAudio 音量调节；针对 macOS 禁用系统音量的 HDMI/DP 外接显示器，自动走硬件 DDC/CI 音量与静音（`VCP 0x62` / `0x8D`）。
- **分辨率、HiDPI 与刷新率**：控制中心风格胶囊滑块（拖动实时预览、松手切换）、独立分辨率折叠列表、HiDPI 开关以及独立刷新率切换菜单。
- **输入源切换与全局快捷键**：支持 DDC/CI 输入源切换（`VCP 0x60`，如 HDMI 1 / DisplayPort 1 / USB-C），支持勾选隐藏未接接口，并内置无需辅助功能权限的 Carbon 全局快捷键（支持单源直切与可见源轮换）。
- **轻量无轮询**：纯 SwiftUI + AppKit 原生菜单栏应用（`LSUIElement`），无后台定时轮询；左键打开控制面板，右键菜单栏图标可刷新显示器或退出。

## 直接下载使用

前往 [Releases](https://github.com/AritimeMAX/MiniDisplay/releases) 下载 `MiniDisplay-v0.1.0-arm64.zip`，解压后将 `MiniDisplay.app` 拖入 `/Applications`（应用程序）即可使用。

> 提示：由于安装包为本地 ad-hoc 签名，首次从网页下载解压打开若被系统提示「已损坏」或拦截，在终端执行一次：
> ```bash
> xattr -cr /Applications/MiniDisplay.app
> ```

## 从源码编译

需要 macOS 13+ 与 Swift 5.9+（Xcode Command Line Tools）：

```bash
./build_app.sh
```

编译完成后会在当前目录生成已签名的 `MiniDisplay.app`，拖入 `/Applications` 即可运行。

## 开源协议

MIT
