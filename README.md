<div align="center">

<img src="assets/images/app_icon.png" alt="Lumen Music" width="96" height="96" />

# Lumen Music · XIANG-z25 版

**把网易云、QQ 音乐、酷狗放进一个好看、顺滑、省电的 Android 播放器**

[![下载](https://img.shields.io/github/v/release/XIANG-z25/Lumen-Music?label=%E4%B8%8B%E8%BD%BD&color=F8566C)](https://github.com/XIANG-z25/Lumen-Music/releases/latest)
[![Android 7.0+](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white)](#安装)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

[简体中文](#亮点) · [English](#english)

<img src="docs/images/hero.jpg" alt="主页、播放页、歌单页和黑胶唱片" />

</div>

本版基于 [lbh66600/Lumen-Music](https://github.com/lbh66600/Lumen-Music) v1.3.1 独立开发，重做了手机端界面、推荐、后台播放和滑动性能，后续与原版分开更新。

## 亮点

### 跟着封面变色的界面

页面背景、播放页和底部播放条都从当前封面取色，深色和浅色主题各有一套配色，强调色可以自选。

<img src="docs/images/themes.jpg" alt="深色歌单页、浅色歌单页和外观设置" />

### 播放页：方形封面或黑胶唱片

点封面看歌词，左右滑切歌，点进度条中间的音质可以切换。喜欢黑胶的话，在「设置 → 外观与主题」里打开，唱臂会随播放和暂停起落。

<p align="center"><img src="docs/images/player.jpg" alt="方形封面播放页和黑胶唱片播放页" width="66%" /></p>

### 待播清单

- 「来自：歌单名」一点就回到那个歌单
- 右上角把整个清单收藏成自己命名的歌单，或者一键清空
- 按住 ≡ 拖动排序，点 ✕ 移除，「历史播放」单独一页

<p align="center"><img src="docs/images/queue.jpg" alt="深色和浅色的待播清单" width="66%" /></p>

### 不再单调的推荐

主页按你选的语种和风格轮流混着推荐，同一位歌手在一组里只出现一次，不想听的歌手可以屏蔽。混搭和新歌可以「换一批」，喜欢就「全部收藏」。

<img src="docs/images/discover.jpg" alt="主页、口味选择和新发现" />

### 字体跟随系统

实时跟随系统的字体大小，行高和卡片会一起变化。Android 12 以上还会使用手机自己的系统字体。

<p align="center"><img src="docs/images/font.jpg" alt="标准字号和 1.3 倍字号的对比" width="66%" /></p>

## 还有这些

| | |
|---|---|
| **三个平台** | 网易云、QQ 音乐、酷狗各自登录（扫码、官网网页登录或 Cookie），也可以开启聚合模式一起搜索和浏览 |
| **底部播放条** | 矮胶囊样式，左右滑动切歌；可选显示当前歌词 |
| **收藏** | 歌单直接收藏到账号；任意列表可整份存进已有或新建的歌单 |
| **音质与输出** | 支持无损和 Hi-Res，可切换播放设备；实际音质取决于账号权限和歌曲版权 |
| **歌词** | 逐行滚动、双语翻译、悬浮桌面歌词、时间偏移校准 |
| **接着上次放** | 打开应用从上次退出时的歌和进度继续，待播清单一起恢复；也可以只恢复不自动播放 |
| **定时关闭** | 播放页「···」里选 10 到 90 分钟或自定义时长，可以设成播完整首歌再停 |
| **高刷** | 刷新率可选智能、最高或 60 Hz；智能模式只在触摸和滑动时请求高刷新率 |
| **后台省电** | 熄屏后由原生服务推进播放，停掉界面的进度、歌词和动画刷新 |
| **曲库管理** | 网易云和酷狗云盘、歌曲下载、本地音乐扫描、可调的缓存上限 |

## 安装

1. 到 [Releases](https://github.com/XIANG-z25/Lumen-Music/releases/latest) 下载 `LumenMusic-*-arm64.apk`
2. 在手机上打开并允许安装

需要 Android 7.0 以上、64 位（arm64）处理器的手机。

> 本版和原版的签名不同，不能互相覆盖安装。装过原版的话要先卸载，应用内的本地记录会被清除，账号里的歌单不受影响。

**平台支持**：本版的开发和测试都在 Android 上进行。Windows 的代码保留自原版，没有针对这一版测试，也不提供安装包；iOS 只有工程框架。

## vivo 原子随身听

已按 OriginOS 媒体卡片的方式提供封面、逐行歌词、进度、喜欢、循环模式和播放列表。不过系统只对固定名单里的包名开放这个入口，`com.lumenmusic.app` 不在名单里，所以 **Releases 里的安装包不会出现在原子随身听中**。

自用时可以借用名单内的包名，自己构建一个：

```bash
flutter build apk --release --target-platform android-arm64 --split-per-abi \
  --android-project-arg=vivoPackage=com.apple.android.music
```

这样的安装包不能与同包名的正版应用共存，请只在自己的手机上用，不要分发。应用里的「设置 → 推荐与通知 → 通知栏播放控件」可以避免通知栏和原子随身听重复显示。

## 自己构建

```bash
flutter pub get
flutter test
flutter build apk --release --target-platform android-arm64 --split-per-abi
cd android && ./gradlew :app:testDebugUnitTest   # 原生代码测试
```

`android/` 默认使用国内的 Gradle 和 Maven 镜像，海外环境可以换回官方源。

## 致谢与许可

- 原项目：[lbh66600/Lumen-Music](https://github.com/lbh66600/Lumen-Music)，感谢原作者的工作
- 播放内核：[media_kit](https://github.com/media-kit/media-kit)（libmpv）
- 以 [MIT License](LICENSE) 发布

**免责声明**：本项目仅用于学习跨平台界面与音频播放技术，与网易云音乐、QQ 音乐、酷狗音乐、Apple 和 vivo 没有任何关联。应用不存储、不分发音频文件，内容由用户登录自己的账号后从各平台接口获取。截图中的专辑封面版权归各自权利人所有。请支持正版音乐，不要用于商业用途。

---

## English

An Android music player for **NetEase Cloud Music**, **QQ Music** and **Kugou**, independently developed from [lbh66600/Lumen-Music](https://github.com/lbh66600/Lumen-Music) v1.3.1. The interface is in Chinese.

- **Colours from the cover** on every page, in dark and light themes
- **Player** with a square cover or a turning record, and a slim bar that is swiped to change songs
- **Queue** that links back to the playlist, can be saved under your own name, sorted and cleared
- **Recommendations** mixed from the languages and genres you pick, with artists you can mute
- **Picks up where you left off**: the last song, its position and the queue come back when the app opens
- **Sleep timer** in the player's menu, optionally letting the song finish first
- **System font size** followed while the app is open, and the phone's own font on Android 12+
- **Smooth and frugal**: high refresh rate only while you touch the screen, native background playback with the screen off

Download the APK from [Releases](https://github.com/XIANG-z25/Lumen-Music/releases/latest) (Android 7.0+, arm64). It is signed with a different key than the original app, so uninstall that one first. Windows code is kept from the original but untested here.

Released under the [MIT License](LICENSE). Not affiliated with any of the music platforms, Apple or vivo. For learning purposes only.
