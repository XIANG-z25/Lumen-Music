<div align="center">

<img src="assets/images/app_icon.png" alt="Lumen Music Icon" width="88" height="88" />

# Lumen Music

**Lumen Music-纯粹听歌 &nbsp; Apple Music 风格的跨平台第三方音乐客户端**

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Android%20%7C%20iOS%20Scaffold-FA243C)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

[简体中文](#简体中文) | [English](#english)

</div>

> **免责声明 / Disclaimer**：本项目仅用于学习跨平台 UI 与音频播放架构，不存储、不分发任何版权音频文件，所有内容均在用户登录账号后从官方接口实时获取。

---

## 简体中文

### 主要特性
- **多平台支持与聚合模式**：支持 **网易云音乐 (W)**、**QQ 音乐 (Q)**、**酷狗音乐 (K)** 独立扫码、**内置官网 WebView 登录（支持手机号 + 短信验证码及滑块验证自动提取凭证）** 与 Cookie 登录；默认单平台视图，可一键开启「聚合模式」汇总推荐、榜单、分类搜索、可折叠分平台资料库、最近播放与跨平台歌曲平替加入歌单。
- **仿 Apple Music 界面**：100% 不透明无残影滑动转场、播放界面歌词精准居中（自适应换行与双语译文高度）、歌单/艺人/搜索页返回保留原滚动位置，以及 Android 端省电磨砂自适应降级，兼顾流畅度与续航表现。
- **无损音质、播放渠道与双端桌面歌词**：基于 `media_kit` (`libmpv`)，支持 Hi-Res / FLAC 无损音质、音质与音频输出渠道切换（Windows 实时切换扬声器/耳机/蓝牙，Android 联动系统媒体输出面板）、高频精准同步且可校准时间偏移（-5.0s ~ +5.0s）的 Windows/Android 悬浮桌面歌词，以及应用内/通知栏/状态栏实时全局歌词与快捷开关。
- **发现、云盘与本地管理**：同步三平台官方分类热搜榜与可单删/清空的本地搜索历史；支持网易云与酷狗我的云盘、歌曲下载、本地音乐扫描及自定义 LRU 歌曲缓存上限（500 MB ~ 10 GB / 不限制）。
- **系统集成优化**：Windows 支持单实例、系统托盘控制与全局快捷键；Android 支持原生 `AudioManager` 音频焦点管理、`MediaSession` 媒体控制、`Notification.Action` / `CustomAction` 歌词开关与小窗适配。
- **高刷与省电（Android）**：设置页可选「智能 / 最高 / 60Hz」刷新率，智能模式只在触摸与滑动时请求屏幕最高刷新率；熄屏后停止进度、歌词与动画的周期性唤醒，后台播放由原生服务独立推进。
- **vivo 原子随身听**：按 OriginOS 媒体卡片的协议提供封面、逐行歌词、进度、喜欢、循环模式与播放列表。系统只向固定名单内的包名开放入口，见下方「vivo 原子随身听构建」。

### 未来计划
- 完善 **iOS** 端正式适配，并探索接入更多音乐平台与插件扩展。

### 关于作者
- 作者本人不懂任何代码及编程语言，全部由 AI 大人构建。

### 快速构建
```bash
flutter pub get
flutter test
flutter build windows --release   # Windows 桌面端
flutter build apk --release       # Android 移动端
cd android && ./gradlew :app:testDebugUnitTest   # Android 原生代码测试
```
> 提示：`android/` 默认配置了国内 Gradle / Maven 镜像，海外环境可按需切换回官方源；Windows 源码构建需确保安装 Visual Studio C++ 桌面开发工具与 NuGet CLI（如 `winget install Microsoft.NuGet`）。

### vivo 原子随身听构建

vivo 没有公开原子随身听的接入文档，系统组件 `com.vivo.musicwidgetmix` 只识别内置名单里的包名，`com.lumenmusic.app` 不在其中。自用时可以借用名单内的包名单独构建一个 APK：

```bash
flutter build apk --release --target-platform android-arm64 --split-per-abi \
  --android-project-arg=vivoPackage=com.apple.android.music
```

这样构建的 APK 不能与同包名的正版应用共存，也不应对外分发。不传 `vivoPackage` 时包名保持 `com.lumenmusic.app`。

---

## English

**Lumen Music** is an open-source, Apple Music-inspired cross-platform third-party music client supporting **NetEase Cloud Music (`W`)**, **QQ Music (`Q`)**, and **Kugou Music (`K`)**, built with Flutter for **Windows** and **Android** (with iOS project scaffolding included).

- **Multi-Platform & Aggregation Mode**: Independent QR, **embedded official WebView login (supporting phone number + SMS + CAPTCHA sliders with automatic credential extraction)**, and Cookie login for NetEase, QQ Music, and Kugou; single-platform mode by default with optional Aggregation Mode featuring collapsible categorized libraries, platform/category filters, and cross-platform track matching.
- **Refined Apple Music-Inspired UI**: Smooth opaque directional transitions, exact variable-height active lyric viewport centering, automatic scroll-offset restoration, customizable themes, and adaptive frosted blur fallback for Android battery saving.
- **Lossless Playback, Audio Routing & Desktop Lyrics**: Powered by `media_kit` (`libmpv`) with Hi-Res / FLAC playback, playback output channel selection (live WASAPI device switching on Windows + Android system output routing), customizable Windows & Android floating desktop lyrics with high-frequency progress sync and manual time-offset calibration, and global status-bar/notification live lyrics with quick toggle controls.
- **Discovery, Cloud & Local Library**: Categorized official hot searches across platforms, manageable local search history, NetEase & Kugou Cloud Drive support, downloads, local audio scanning, and user-configurable LRU audio cache limits.
- **Native System Integration**: Windows single-instance, tray residency, and global hotkeys; Android `AudioFocus` management, `MediaSession` controls, notification custom actions, and split-screen/small-window layouts.
- **Roadmap**: Potential future support for full **iOS** release and additional music platforms.
- **About the Author**: The author does not know any code or programming languages; this entire project was built by AI.

## 📄 License

[MIT License](LICENSE)
