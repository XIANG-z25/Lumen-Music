import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/legacy.dart';

import '../../core/system/windows_tray_service.dart';
import '../../models/music_models.dart';
import '../../models/settings_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../pages/artist_detail_page.dart';
import '../pages/browse_page.dart';
import '../pages/cloud_drive_page.dart';
import '../pages/created_playlists_page.dart';
import '../pages/listen_now_page.dart';
import '../pages/local_music_page.dart';
import '../pages/login_dialog.dart';
import '../pages/lyrics_overlay.dart';
import '../pages/playlist_detail_page.dart';
import '../pages/recent_played_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/subscribed_collections_page.dart';
import '../widgets/album_art.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/smooth_page_switcher.dart';

class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell>
    with WindowListener {
  final TextEditingController _searchController = TextEditingController();
  bool _avatarHovered = false;
  bool _shownTrayBalloonOnce = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      windowManager.addListener(this);
      unawaited(windowManager.setPreventClose(true));
    }
    if (Platform.isWindows) {
      WindowsTrayService.instance.init(onAction: _handleTrayAction);
      unawaited(_syncTrayInit());
    }
  }

  @override
  void dispose() {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      windowManager.removeListener(this);
    }
    if (Platform.isWindows) {
      WindowsTrayService.instance.dispose();
    }
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _syncTrayInit() async {
    final behavior = ref.read(settingsProvider).closeButtonBehavior;
    await WindowsTrayService.instance.setCloseBehavior(
      behavior == CloseButtonBehavior.minimizeToTray,
    );
    await _refreshTrayState();
  }

  Future<void> _refreshTrayState() async {
    if (!Platform.isWindows) return;
    final player = ref.read(playerProvider);
    final song = player.currentSong;
    final tooltip = song == null
        ? 'Lumen Music — 网易云客户端'
        : '${song.name} - ${song.artistNames}';

    await WindowsTrayService.instance.updateState(
      tooltip: tooltip,
      songTitle: song?.name ?? '',
      isPlaying: player.isPlaying,
    );
  }

  Future<void> _exitApplication() async {
    try {
      await ref.read(playerProvider.notifier).disposeAudioForExit();
    } catch (_) {}
    if (Platform.isWindows) {
      try {
        await windowManager.setPreventClose(false);
      } catch (_) {}
      await WindowsTrayService.instance.exitApp();
      return;
    }
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
    exit(0);
  }

  Future<void> _handleCloseButton() async {
    final behavior = ref.read(settingsProvider).closeButtonBehavior;
    if (behavior == CloseButtonBehavior.minimizeToTray && Platform.isWindows) {
      final showBalloon = !_shownTrayBalloonOnce;
      _shownTrayBalloonOnce = true;
      await WindowsTrayService.instance.hideToTray(showBalloon: showBalloon);
    } else {
      await _exitApplication();
    }
  }

  @override
  void onWindowClose() {
    unawaited(_handleCloseButton());
  }

  void _handleTrayAction(String action) {
    switch (action) {
      case 'play_pause':
        unawaited(ref.read(playerProvider.notifier).togglePlayPause());
      case 'prev':
        unawaited(ref.read(playerProvider.notifier).previous());
      case 'next':
        unawaited(ref.read(playerProvider.notifier).next());
      case 'exit':
        unawaited(_exitApplication());
    }
  }

  KeyEventResult _handleAppKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final settings = ref.read(settingsProvider);
    if (!settings.enableShortcuts) return KeyEventResult.ignored;

    final primaryWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (primaryWidget is EditableText) {
      return KeyEventResult.ignored;
    }

    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed;
    final alt = keyboard.isAltPressed;
    final shift = keyboard.isShiftPressed;
    final keyId = event.logicalKey.keyId;

    for (final entry in settings.shortcuts.entries) {
      final b = entry.value;
      if (b.keyId == keyId &&
          b.ctrl == ctrl &&
          b.alt == alt &&
          b.shift == shift) {
        ref.read(settingsProvider.notifier).triggerShortcutAction(entry.key);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final nav = ref.watch(navigationProvider);

    ref.listen<String?>(
      playerProvider.select((s) => s.errorMessage),
      (prev, next) {
        if (next != null && next != prev) {
          showAppToast(context, next);
          ref.read(playerProvider.notifier).clearError();
        }
      },
    );

    ref.listen<int?>(
      playerProvider.select((s) => s.currentSong?.id),
      (_, __) => unawaited(_refreshTrayState()),
    );
    ref.listen<bool>(
      playerProvider.select((s) => s.isPlaying),
      (_, __) => unawaited(_refreshTrayState()),
    );
    ref.listen<CloseButtonBehavior>(
      settingsProvider.select((s) => s.closeButtonBehavior),
      (_, next) => unawaited(
        WindowsTrayService.instance.setCloseBehavior(
          next == CloseButtonBehavior.minimizeToTray,
        ),
      ),
    );

    return Focus(
      onKeyEvent: _handleAppKeyEvent,
      child: Scaffold(
        backgroundColor: p.windowBg,
        body: Stack(
          children: [
            Row(
              children: [
                _buildSidebar(context, nav),
                Expanded(
                  child: Column(
                    children: [
                      _TopTransportBar(onClosePressed: _handleCloseButton),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: SmoothPageSwitcher(
                                pageKey: ValueKey<String>(nav.contentKey),
                                transition: nav.transition,
                                child: _buildMainContent(nav),
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 240),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) =>
                                  ClipRect(
                                child: SizeTransition(
                                  axis: Axis.horizontal,
                                  axisAlignment: -1.0,
                                  sizeFactor: animation,
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                ),
                              ),
                              child: nav.showQueueDrawer
                                  ? const QueueDrawer(
                                      key: ValueKey('desktop-queue'),
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey('desktop-queue-empty'),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            // Fullscreen Apple Music Lyrics Overlay
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !nav.showLyricsOverlay,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0, 0.08),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: nav.showLyricsOverlay
                      ? const LyricsOverlay(key: ValueKey('lyrics-overlay'))
                      : const SizedBox.shrink(key: ValueKey('lyrics-empty')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, NavigationState nav) {
    final p = context.palette;
    final auth = ref.watch(authProvider);

    return RepaintBoundary(
      child: Container(
        width: 242,
        decoration: BoxDecoration(
          color: p.sidebarBg,
          border: Border(
            right: BorderSide(color: p.divider),
          ),
        ),
        child: Column(
          children: [
            // Drag area + App title
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) {
                if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
                  windowManager.startDragging();
                }
              },
              child: Container(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.asset(
                        'assets/images/app_icon.png',
                        width: 24,
                        height: 24,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Lumen Music',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Search box
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
              child: SizedBox(
                height: 34,
                child: TextField(
                  controller: _searchController,
                  onSubmitted: (value) {
                    ref.read(navigationProvider.notifier).openSearch(value);
                  },
                  style: TextStyle(
                    fontSize: 13,
                    color: p.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: '搜索',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: p.textTertiary,
                    ),
                    prefixIcon: Icon(
                      CupertinoIcons.search,
                      size: 15,
                      color: p.textTertiary,
                    ),
                    contentPadding: EdgeInsets.zero,
                    filled: true,
                    fillColor: p.inputBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: p.divider),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: p.divider),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: p.accent),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _SidebarNavItem(
                    icon: CupertinoIcons.play_circle_fill,
                    label: '现在就听',
                    selected: nav.section == AppSection.listenNow,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.listenNow),
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.square_grid_2x2_fill,
                    label: '浏览',
                    selected: nav.section == AppSection.browse,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.browse),
                  ),
                  const SizedBox(height: 16),
                  const _SidebarGroupTitle('资料库'),
                  _SidebarNavItem(
                    icon: CupertinoIcons.heart_fill,
                    label: '我喜欢的音乐',
                    selected: nav.section == AppSection.favorites ||
                        (nav.section == AppSection.playlist &&
                            nav.selectedPlaylistId == auth.favoritePlaylist?.id &&
                            auth.favoritePlaylist != null),
                    onTap: () {
                      final fav = auth.favoritePlaylist;
                      if (fav != null) {
                        ref
                            .read(navigationProvider.notifier)
                            .openPlaylist(fav.id, title: fav.name);
                      } else {
                        showDialog<bool>(
                          context: context,
                          builder: (_) => const LoginDialog(),
                        );
                      }
                    },
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.music_albums_fill,
                    label: '我创建的歌单',
                    selected: nav.section == AppSection.createdPlaylists,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.createdPlaylists),
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.music_note_list,
                    label: '我收藏的歌单',
                    selected: nav.section == AppSection.subscribedPlaylists,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.subscribedPlaylists),
                  ),
                  _SidebarNavItem(
                    icon: Icons.album_rounded,
                    label: '我收藏的专辑',
                    selected: nav.section == AppSection.subscribedAlbums,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.subscribedAlbums),
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.clock_fill,
                    label: '最近播放',
                    selected: nav.section == AppSection.recentPlayed,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.recentPlayed),
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.folder_fill,
                    label: '本地音乐',
                    selected: nav.section == AppSection.localMusic,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.localMusic),
                  ),
                  _SidebarNavItem(
                    icon: CupertinoIcons.cloud_fill,
                    label: '我的云盘',
                    selected: nav.section == AppSection.cloudDrive,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .goToSection(AppSection.cloudDrive),
                  ),
                ],
              ),
            ),
            // Account footer (clicking avatar/profile opens Personalized Settings)
            Divider(color: p.divider, height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: auth.isLoggedIn
                  ? Row(
                      children: [
                        Expanded(
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            onEnter: (_) =>
                                setState(() => _avatarHovered = true),
                            onExit: (_) =>
                                setState(() => _avatarHovered = false),
                            child: Tooltip(
                              message: '点击头像打开个性化设置',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => ref
                                    .read(navigationProvider.notifier)
                                    .openSettings(),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: nav.section == AppSection.settings
                                        ? p.surfaceElevated
                                        : (_avatarHovered
                                            ? p.hoverBg
                                            : Colors.transparent),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: p.surfaceElevated,
                                        backgroundImage:
                                            auth.user!.avatarUrl.isNotEmpty
                                                ? NeteaseNetworkImage(
                                                    auth.user!.avatarUrl,
                                                  )
                                                : null,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              auth.user!.nickname,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w500,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              auth.user!.vipType > 0
                                                  ? '黑胶 VIP · 设置'
                                                  : '网易云用户 · 设置',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        CupertinoIcons.gear,
                                        size: 14,
                                        color:
                                            nav.section == AppSection.settings
                                                ? p.accent
                                                : p.textTertiary,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          tooltip: '退出登录',
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              ref.read(authProvider.notifier).logout(),
                          icon: Icon(
                            CupertinoIcons.square_arrow_right,
                            size: 16,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Tooltip(
                            message: '个性化设置',
                            child: GestureDetector(
                              onTap: () => ref
                                  .read(navigationProvider.notifier)
                                  .openSettings(),
                              child: CircleAvatar(
                                radius: 17,
                                backgroundColor:
                                    nav.section == AppSection.settings
                                        ? p.accent.withValues(alpha: 0.2)
                                        : p.surfaceElevated,
                                child: Icon(
                                  CupertinoIcons.gear_alt_fill,
                                  size: 17,
                                  color: nav.section == AppSection.settings
                                      ? p.accent
                                      : p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => showDialog<bool>(
                              context: context,
                              builder: (_) => const LoginDialog(),
                            ),
                            icon: const Icon(
                              CupertinoIcons.person_crop_circle,
                              size: 16,
                            ),
                            label: const Text('登录账号',
                                style: TextStyle(fontSize: 13)),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accent,
                              foregroundColor: Colors.white,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainContent(NavigationState nav) {
    return switch (nav.section) {
      AppSection.listenNow => const ListenNowPage(),
      AppSection.browse => const BrowsePage(),
      AppSection.search => SearchPage(query: nav.searchQuery),
      AppSection.libraryHome => const CreatedPlaylistsPage(),
      AppSection.createdPlaylists => const CreatedPlaylistsPage(),
      AppSection.subscribedPlaylists => const SubscribedPlaylistsPage(),
      AppSection.subscribedAlbums => const SubscribedAlbumsPage(),
      AppSection.recentPlayed => const RecentPlayedPage(),
      AppSection.localMusic => const LocalMusicPage(),
      AppSection.cloudDrive => const CloudDrivePage(),
      AppSection.settings => const SettingsPage(),
      AppSection.favorites || AppSection.playlist => nav.selectedPlaylistId != null
          ? PlaylistDetailPage(playlistId: nav.selectedPlaylistId!)
          : const ListenNowPage(),
      AppSection.album => nav.selectedAlbumId != null
          ? AlbumDetailPage(albumId: nav.selectedAlbumId!)
          : const ListenNowPage(),
      AppSection.artist => nav.selectedArtistId != null
          ? ArtistDetailPage(artistId: nav.selectedArtistId!)
          : const ListenNowPage(),
    };
  }
}

class _TopTransportBar extends ConsumerWidget {
  final VoidCallback onClosePressed;

  const _TopTransportBar({required this.onClosePressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isBuffering = ref.watch(playerProvider.select((s) => s.isBuffering));
    final loadingStatus =
        ref.watch(playerProvider.select((s) => s.loadingStatus));
    final isShuffled = ref.watch(playerProvider.select((s) => s.isShuffled));
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final actualQualityLabel =
        ref.watch(playerProvider.select((s) => s.actualQualityLabel));
    final preferredQuality =
        ref.watch(playerProvider.select((s) => s.preferredQuality));
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final isMuted = ref.watch(playerProvider.select((s) => s.isMuted));
    final showLyricsOverlay =
        ref.watch(navigationProvider.select((n) => n.showLyricsOverlay));
    final showQueueDrawer =
        ref.watch(navigationProvider.select((n) => n.showQueueDrawer));

    return RepaintBoundary(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) {
          if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
            windowManager.startDragging();
          }
        },
        child: Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: p.topBarBg,
            border: Border(
              bottom: BorderSide(color: p.divider),
            ),
          ),
          child: Row(
            children: [
              // Transport controls
              IconButton(
                tooltip: '随机播放',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(playerProvider.notifier).toggleShuffle(),
                icon: Icon(
                  CupertinoIcons.shuffle,
                  size: 15,
                  color: isShuffled ? p.accent : p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: '上一首',
                visualDensity: VisualDensity.compact,
                onPressed: () => ref.read(playerProvider.notifier).previous(),
                icon: Icon(
                  CupertinoIcons.backward_fill,
                  size: 17,
                  color: p.textPrimary,
                ),
              ),
              IconButton(
                tooltip: isPlaying ? '暂停' : '播放',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(playerProvider.notifier).togglePlayPause(),
                icon: Icon(
                  isPlaying
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                  size: 23,
                  color: p.textPrimary,
                ),
              ),
              IconButton(
                tooltip: '下一首',
                visualDensity: VisualDensity.compact,
                onPressed: () => ref.read(playerProvider.notifier).next(),
                icon: Icon(
                  CupertinoIcons.forward_fill,
                  size: 17,
                  color: p.textPrimary,
                ),
              ),
              IconButton(
                tooltip: '循环模式',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(playerProvider.notifier).cycleRepeatMode(),
                icon: Icon(
                  repeatMode == PlayRepeatMode.one
                      ? CupertinoIcons.repeat_1
                      : CupertinoIcons.repeat,
                  size: 15,
                  color: repeatMode == PlayRepeatMode.off
                      ? p.textSecondary
                      : p.accent,
                ),
              ),
              const SizedBox(width: 8),
              // Apple Music Center LCD Now Playing Pill
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: MouseRegion(
                      cursor: song != null
                          ? SystemMouseCursors.click
                          : SystemMouseCursors.basic,
                      child: GestureDetector(
                        onTap: song == null
                            ? null
                            : () => ref
                                .read(navigationProvider.notifier)
                                .toggleLyricsOverlay(true),
                        child: Container(
                          height: 44,
                          decoration: BoxDecoration(
                            color: p.lcdBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.divider),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            children: [
                              if (song == null)
                                Center(
                                  child: Icon(
                                    CupertinoIcons.music_note_2,
                                    size: 18,
                                    color: p.textTertiary,
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    AlbumArt(
                                      url: song.coverUrl,
                                      size: 44,
                                      borderRadius: 0,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  song.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              if (actualQualityLabel !=
                                                  null) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: p.isDark
                                                        ? Colors.white
                                                            .withValues(
                                                                alpha: 0.1)
                                                        : Colors.black
                                                            .withValues(
                                                                alpha: 0.08),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            3),
                                                  ),
                                                  child: Text(
                                                    actualQualityLabel,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.textSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            isBuffering &&
                                                    loadingStatus != null &&
                                                    loadingStatus.isNotEmpty
                                                ? loadingStatus
                                                : '${song.artistNames} — ${song.album.name}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isBuffering &&
                                                      loadingStatus != null
                                                  ? p.accent
                                                  : p.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isBuffering)
                                      const Padding(
                                        padding: EdgeInsets.only(right: 6),
                                        child: CupertinoActivityIndicator(
                                          radius: 7,
                                        ),
                                      ),
                                    const _LcdTimeLabel(),
                                  ],
                                ),
                              if (song != null) const _LcdProgressOverlay(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const _TopSleepTimerBadge(),
              // Volume + Quality + Lyrics + Queue + Window Controls
              IconButton(
                tooltip: isMuted ? '取消静音' : '静音',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(playerProvider.notifier).toggleMute(),
                icon: Icon(
                  isMuted || volume == 0
                      ? CupertinoIcons.volume_off
                      : CupertinoIcons.volume_up,
                  size: 16,
                  color: p.textSecondary,
                ),
              ),
              SizedBox(
                width: 64,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5,
                    ),
                    overlayShape: SliderComponentShape.noOverlay,
                    activeTrackColor: p.textSecondary,
                    inactiveTrackColor: p.isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.black.withValues(alpha: 0.14),
                    thumbColor: p.isDark ? Colors.white : p.textPrimary,
                  ),
                  child: Slider(
                    value: isMuted ? 0 : volume,
                    onChanged: (v) =>
                        ref.read(playerProvider.notifier).setVolume(v),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<AudioQuality>(
                tooltip: '音质设置 (${preferredQuality.label})',
                color: p.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
                onSelected: (q) =>
                    ref.read(playerProvider.notifier).setPreferredQuality(q),
                itemBuilder: (_) => [
                  for (final q in AudioQuality.values.reversed)
                    PopupMenuItem<AudioQuality>(
                      value: q,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 18,
                            child: preferredQuality == q
                                ? const Icon(
                                    CupertinoIcons.checkmark_alt,
                                    size: 15,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            q.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: preferredQuality == q
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            q.subtitle,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: p.isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.waveform,
                        size: 13,
                        color: p.accent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        preferredQuality.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '歌词',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(navigationProvider.notifier).toggleLyricsOverlay(),
                icon: Icon(
                  CupertinoIcons.quote_bubble,
                  size: 16,
                  color: showLyricsOverlay ? p.accent : p.textSecondary,
                ),
              ),
              IconButton(
                tooltip: '待播清单',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(navigationProvider.notifier).toggleQueueDrawer(),
                icon: Icon(
                  CupertinoIcons.list_bullet,
                  size: 16,
                  color: showQueueDrawer ? p.accent : p.textSecondary,
                ),
              ),
              if (Platform.isWindows) ...[
                const SizedBox(width: 6),
                _WindowControlButton(
                  icon: CupertinoIcons.minus,
                  onTap: () => windowManager.minimize(),
                ),
                _WindowControlButton(
                  icon: CupertinoIcons.square,
                  size: 12,
                  onTap: () async {
                    if (await windowManager.isMaximized()) {
                      await windowManager.unmaximize();
                    } else {
                      await windowManager.maximize();
                    }
                  },
                ),
                _WindowControlButton(
                  icon: CupertinoIcons.xmark,
                  isClose: true,
                  onTap: onClosePressed,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LcdTimeLabel extends ConsumerWidget {
  const _LcdTimeLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));

    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Text(
        '${formatDuration(position)} / ${formatDuration(duration)}',
        style: TextStyle(
          fontSize: 10.5,
          color: p.textTertiary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LcdProgressOverlay extends ConsumerWidget {
  const _LcdProgressOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Positioned(
      left: 44,
      right: 0,
      bottom: 0,
      child: _LcdProgressScrubber(
        progress: progress,
        duration: duration,
        onSeek: (target) => ref.read(playerProvider.notifier).seek(target),
      ),
    );
  }
}

class _TopSleepTimerBadge extends ConsumerWidget {
  const _TopSleepTimerBadge();

  String _formatCountdownShort(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final remaining =
        ref.watch(settingsProvider.select((s) => s.sleepTimerRemaining));
    final afterTrack =
        ref.watch(settingsProvider.select((s) => s.sleepAfterCurrentTrack));

    if (remaining == null && !afterTrack) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: '定时关闭进行中，点击调整或取消',
        child: InkWell(
          onTap: () => ref.read(navigationProvider.notifier).openSettings(),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.moon_stars_fill,
                  size: 12,
                  color: p.accent,
                ),
                const SizedBox(width: 4),
                Text(
                  afterTrack ? '本曲后' : _formatCountdownShort(remaining!),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarGroupTitle extends StatelessWidget {
  final String title;
  const _SidebarGroupTitle(this.title);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: p.textTertiary,
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 34,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.selected
                ? p.surfaceElevated
                : (_hovered ? p.hoverBg : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 16,
                color: widget.selected ? p.accent : p.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: widget.selected ? p.textPrimary : p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LcdProgressScrubber extends StatefulWidget {
  final double progress;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  const _LcdProgressScrubber({
    required this.progress,
    required this.duration,
    required this.onSeek,
  });

  @override
  State<_LcdProgressScrubber> createState() => _LcdProgressScrubberState();
}

class _LcdProgressScrubberState extends State<_LcdProgressScrubber> {
  bool _hovered = false;
  double? _dragProgress;

  void _seekFromLocalX(double dx, double width, {bool commit = false}) {
    if (width <= 0 || widget.duration.inMilliseconds <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragProgress = ratio);
    if (commit) {
      final target = Duration(
        milliseconds: (ratio * widget.duration.inMilliseconds).round(),
      );
      widget.onSeek(target);
      setState(() => _dragProgress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final displayProgress = (_dragProgress ?? widget.progress).clamp(0.0, 1.0);
    final active = _hovered || _dragProgress != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _seekFromLocalX(
              details.localPosition.dx,
              width,
              commit: true,
            ),
            onHorizontalDragStart: (details) => _seekFromLocalX(
              details.localPosition.dx,
              width,
            ),
            onHorizontalDragUpdate: (details) => _seekFromLocalX(
              details.localPosition.dx,
              width,
            ),
            onHorizontalDragEnd: (_) {
              final ratio = _dragProgress;
              if (ratio != null && widget.duration.inMilliseconds > 0) {
                widget.onSeek(
                  Duration(
                    milliseconds:
                        (ratio * widget.duration.inMilliseconds).round(),
                  ),
                );
              }
              setState(() => _dragProgress = null);
            },
            child: SizedBox(
              height: 12,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      height: active ? 4 : 2.5,
                      width: width,
                      color: p.isDark
                          ? Colors.white.withValues(alpha: 0.1)
                          : Colors.black.withValues(alpha: 0.1),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      height: active ? 4 : 2.5,
                      width: width * displayProgress,
                      color: p.accent,
                    ),
                    if (active)
                      Positioned(
                        left: (width * displayProgress - 5).clamp(
                          0.0,
                          (width - 10).clamp(0.0, width),
                        ),
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: p.isDark ? Colors.white : p.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  final IconData icon;
  final double size;
  final bool isClose;
  final VoidCallback onTap;

  const _WindowControlButton({
    required this.icon,
    this.size = 14,
    this.isClose = false,
    required this.onTap,
  });

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 32,
          height: 28,
          decoration: BoxDecoration(
            color: _hovered
                ? (widget.isClose ? const Color(0xFFE81123) : p.hoverBg)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.center,
          child: Icon(
            widget.icon,
            size: widget.size,
            color: (_hovered && widget.isClose) ? Colors.white : p.textSecondary,
          ),
        ),
      ),
    );
  }
}
