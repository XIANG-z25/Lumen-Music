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
- **多平台支持与聚合模式**：支持 **网易云音乐 (W)**、**QQ 音乐 (Q)**、**酷狗音乐 (K)** 独立扫码 / Cookie 登录；默认单平台视图，可一键开启「聚合模式」汇总推荐、榜单、分类搜索、可折叠分平台资料库、最近播放与跨平台歌曲平替加入歌单。
- **仿 Apple Music 界面**：磨砂质感导航与流畅过渡动效，支持 **Windows 桌面端** 与 **Android 移动端**（含 iOS 工程结构）。
- **无损音质与歌词**：基于 `media_kit` (`libmpv`)，支持 Hi-Res / FLAC 无损 / 极高 / 标准音质切换、同步翻译 / 逐字 KRC 歌词与完整歌单加载。
- **发现、资料库与本地音乐**：歌单、艺人、专辑多维搜索与详情页，支持网易云网盘、歌曲下载、本地音乐扫描及自定义主题配色。
- **双端系统适配**：Windows 支持单实例、系统托盘驻留/退出与全局快捷键；Android 支持 `MediaSession` 媒体控制、底部栏双击快捷手势与小窗适配。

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
```
> 提示：`android/` 默认配置了国内 Gradle / Maven 镜像，海外环境可按需切换回官方源。

---

## English

**Lumen Music** is an open-source, Apple Music-inspired cross-platform third-party music client supporting **NetEase Cloud Music (`W`)**, **QQ Music (`Q`)**, and **Kugou Music (`K`)**, built with Flutter for **Windows** and **Android** (with iOS project scaffolding included).

- **Multi-Platform & Aggregation Mode**: Independent QR / Cookie login for NetEase, QQ Music, and Kugou; clean single-platform mode by default with optional Aggregation Mode featuring collapsible categorized libraries, platform/category search filters, and cross-platform track matching.
- **Apple Music-Inspired UI**: Frosted navigation, smooth transitions, custom accent themes, Windows tray & global hotkeys, and Android `MediaSession` controls.
- **Lossless Playback & Lyrics**: Powered by `media_kit` (`libmpv`) with FLAC / Hi-Res playback, synchronized & KRC lyrics, and full-playlist loading.
- **Library & Discovery**: Search tracks, playlists, artists, and albums; manage cloud drive, downloads, and local audio.
- **Roadmap**: Potential future support for full **iOS** release and additional music platforms.
- **About the Author**: The author does not know any code or programming languages; this entire project was built by AI.

## 📄 License

[MIT License](LICENSE)
