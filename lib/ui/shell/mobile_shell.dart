import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/system/android_system_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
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
import '../pages/mobile_library_home_page.dart';
import '../pages/playlist_detail_page.dart';
import '../pages/recent_played_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/subscribed_collections_page.dart';
import '../widgets/adaptive_blur.dart';
import '../widgets/album_art.dart';
import '../widgets/desktop_lyrics_customizer.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/smooth_page_switcher.dart';

class MobileShell extends ConsumerStatefulWidget {
  const MobileShell({super.key});

  @override
  ConsumerState<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends ConsumerState<MobileShell> {
  final PageStorageBucket _pageStorageBucket = PageStorageBucket();

  /// The player sheet has finished opening and hides everything below it.
  bool _playerCoversShell = false;

  Object? _contentIdentity;
  Widget? _content;

  @override
  void initState() {
    super.initState();
    AndroidAudioService.instance.setOpenNowPlayingHandler(_openNowPlayingIfReady);
  }

  @override
  void dispose() {
    AndroidAudioService.instance.setOpenNowPlayingHandler(null);
    super.dispose();
  }

  void _openNowPlayingIfReady() {
    if (!mounted) return;
    if (ref.read(playerProvider).currentSong != null) {
      ref.read(navigationProvider.notifier).toggleLyricsOverlay(true);
    }
  }

  int _tabIndexFor(AppSection section) {
    return switch (section) {
      AppSection.listenNow => 0,
      AppSection.browse => 1,
      AppSection.search => 3,
      AppSection.libraryHome ||
      AppSection.favorites ||
      AppSection.createdPlaylists ||
      AppSection.subscribedPlaylists ||
      AppSection.subscribedAlbums ||
      AppSection.recentPlayed ||
      AppSection.localMusic ||
      AppSection.cloudDrive ||
      AppSection.playlist ||
      AppSection.album ||
      AppSection.artist ||
      AppSection.settings =>
        2,
    };
  }

  void _onSelectTab(int index) {
    final notifier = ref.read(navigationProvider.notifier);
    switch (index) {
      case 0:
        notifier.goToSection(AppSection.listenNow);
      case 1:
        notifier.goToSection(AppSection.browse);
      case 2:
        notifier.goToSection(AppSection.libraryHome);
      case 3:
        notifier.goToSection(AppSection.search);
    }
  }

  void _onDoubleTapTab(int index) {
    switch (index) {
      case 0:
        unawaited(_handleDoubleTapListenNow());
      case 2:
        _handleDoubleTapLibrary();
      case 3:
        ref.read(navigationProvider.notifier).requestSearchFocus();
    }
  }

  Future<void> _handleDoubleTapListenNow() async {
    ref.read(navigationProvider.notifier).goToSection(AppSection.listenNow);
    final auth = ref.read(authProvider);
    final current = ref.read(listenNowProvider).asData?.value;
    if (current != null && current.dailySongs.isNotEmpty) {
      await ref
          .read(playerProvider.notifier)
          .playQueue(current.dailySongs, initialIndex: 0);
      if (mounted) showAppToast(context, '开始播放每日推荐');
      return;
    }
    if (!auth.isLoggedIn && !auth.isLoading) {
      if (!mounted) return;
      showAppToast(context, '请先登录后播放每日推荐');
      await showDialog<bool>(
        context: context,
        builder: (_) => const LoginDialog(),
      );
      return;
    }
    if (mounted) showAppToast(context, '正在加载每日推荐...');
    try {
      final data = await ref.read(listenNowProvider.future);
      if (!mounted) return;
      if (data.dailySongs.isNotEmpty) {
        await ref
            .read(playerProvider.notifier)
            .playQueue(data.dailySongs, initialIndex: 0);
        if (mounted) showAppToast(context, '开始播放每日推荐');
      } else {
        showAppToast(context, '暂无每日推荐歌曲');
      }
    } catch (_) {
      if (mounted) showAppToast(context, '加载每日推荐失败');
    }
  }

  void _handleDoubleTapLibrary() {
    final nav = ref.read(navigationProvider.notifier);
    nav.goToSection(AppSection.libraryHome);
    final auth = ref.read(authProvider);
    final activePlatform = ref.read(effectivePlatformProvider);
    final fav = auth.favoritePlaylistFor(activePlatform) ?? auth.favoritePlaylist;
    if (fav != null) {
      nav.openPlaylistItem(fav);
      return;
    }
    if (auth.isLoading) {
      showAppToast(context, '正在同步「我喜欢的音乐」...');
      return;
    }
    showAppToast(context, '请先登录查看「我喜欢的音乐」');
    showDialog<bool>(
      context: context,
      builder: (_) => LoginDialog(initialPlatform: activePlatform),
    );
  }

  /// Returns the same widget instance while the route is unchanged. Opening the
  /// player or the queue also updates [navigationProvider]; without this the
  /// visible page would be rebuilt in the first frame of the sheet animation.
  Widget _contentFor(NavigationState nav) {
    final identity = (
      nav.routeId,
      nav.section,
      nav.searchQuery,
      nav.selectedPlaylistTarget,
      nav.selectedAlbumTarget,
      nav.selectedArtistTarget,
    );
    if (_contentIdentity != identity) {
      _contentIdentity = identity;
      _content = _buildMainContent(nav);
    }
    return _content!;
  }

  void _setPlayerCoversShell(bool value) {
    if (_playerCoversShell == value) return;
    setState(() => _playerCoversShell = value);
  }

  Widget _buildMainContent(NavigationState nav) {
    final page = switch (nav.section) {
      AppSection.listenNow => const ListenNowPage(),
      AppSection.browse => const BrowsePage(),
      AppSection.search => SearchPage(query: nav.searchQuery),
      AppSection.libraryHome => const MobileLibraryHomePage(),
      AppSection.createdPlaylists => const CreatedPlaylistsPage(),
      AppSection.subscribedPlaylists => const SubscribedPlaylistsPage(),
      AppSection.subscribedAlbums => const SubscribedAlbumsPage(),
      AppSection.recentPlayed => const RecentPlayedPage(),
      AppSection.localMusic => const LocalMusicPage(),
      AppSection.cloudDrive => const CloudDrivePage(),
      AppSection.settings => const SettingsPage(),
      AppSection.favorites || AppSection.playlist =>
        nav.selectedPlaylistTarget != null
            ? PlaylistDetailPage(target: nav.selectedPlaylistTarget!)
            : const MobileLibraryHomePage(),
      AppSection.album => nav.selectedAlbumTarget != null
          ? AlbumDetailPage(target: nav.selectedAlbumTarget!)
          : const MobileLibraryHomePage(),
      AppSection.artist => nav.selectedArtistTarget != null
          ? ArtistDetailPage(target: nav.selectedArtistTarget!)
          : const MobileLibraryHomePage(),
    };
    return RouteStorageScope(
      routeKey: 'r${nav.routeId}',
      child: page,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final nav = ref.watch(navigationProvider);
    final hasSong =
        ref.watch(playerProvider.select((s) => s.currentSong != null));

    ref.listen<String?>(
      playerProvider.select((s) => s.errorMessage),
      (prev, next) {
        if (next != null && next != prev) {
          showAppToast(context, next);
          ref.read(playerProvider.notifier).clearError();
        }
      },
    );

    ref.listen<int>(
      settingsProvider.select((s) => s.openDesktopLyricsCustomizerSeq),
      (prev, next) {
        if (prev != null && next != prev && mounted) {
          unawaited(showDesktopLyricsCustomizerDialog(context));
        }
      },
    );

    final tabIndex = _tabIndexFor(nav.section);

    // Uncover in the same frame the sheet starts to close.
    if (!nav.showLyricsOverlay) _playerCoversShell = false;
    final covered = _playerCoversShell;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final curNav = ref.read(navigationProvider);
        final notifier = ref.read(navigationProvider.notifier);
        if (curNav.showQueueDrawer) {
          notifier.toggleQueueDrawer(false);
          return;
        }
        if (curNav.showLyricsOverlay) {
          notifier.toggleLyricsOverlay(false);
          return;
        }
        if (curNav.canGoBack) {
          notifier.goBack();
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        backgroundColor: p.windowBg,
        body: Stack(
          children: [
            Positioned.fill(
              child: _CoveredWhen(
                covered: covered,
                child: SafeArea(
                  bottom: false,
                  child: PageStorage(
                    bucket: _pageStorageBucket,
                    child: SmoothPageSwitcher(
                      pageKey: ValueKey<String>(nav.contentKey),
                      transition: nav.transition,
                      child: _contentFor(nav),
                    ),
                  ),
                ),
              ),
            ),

            // Bottom floating iOS Apple Music Mini-Player + Frosted Tab Bar
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _CoveredWhen(
                covered: covered,
                // Keeps the bars in their own layer: lists scroll beneath them
                // without re-recording their paint commands.
                child: RepaintBoundary(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasSong) const _MobileMiniPlayerBar(),
                      _IosBottomTabBar(
                        currentIndex: tabIndex,
                        onTap: _onSelectTab,
                        onDoubleTap: _onDoubleTapTab,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            Positioned.fill(
              child: _SlideSheetOverlay(
                visible: nav.showLyricsOverlay,
                onDismiss: () => ref
                    .read(navigationProvider.notifier)
                    .toggleLyricsOverlay(false),
                scrimMaxAlpha: 0.5,
                enableDragDismiss: true,
                startCornerRadius: 26,
                endCornerRadius: 0,
                onFullyOpenChanged: _setPlayerCoversShell,
                child: const LyricsOverlay(),
              ),
            ),

            Positioned.fill(
              child: _SlideSheetOverlay(
                visible: nav.showQueueDrawer,
                onDismiss: () => ref
                    .read(navigationProvider.notifier)
                    .toggleQueueDrawer(false),
                dismissOnScrimTap: true,
                enableDragDismiss: true,
                heightFactor: 0.72,
                startCornerRadius: 20,
                endCornerRadius: 20,
                child: QueueDrawer(darkGlass: nav.showLyricsOverlay),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stops painting, hit testing and tickers below an opaque full-screen sheet
/// while keeping page state and scroll offsets.
class _CoveredWhen extends StatelessWidget {
  final bool covered;
  final Widget child;

  const _CoveredWhen({required this.covered, required this.child});

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: covered,
      child: TickerMode(enabled: !covered, child: child),
    );
  }
}

/// Playback progress along the bottom edge of the mini player.
///
/// The position changes several times per second but moves the bar by only a
/// pixel or two, so it repaints when the visible width changes and not before.
class _MiniProgressLine extends StatefulWidget {
  final ValueListenable<Duration> position;
  final Duration duration;
  final Color trackColor;
  final Color color;

  const _MiniProgressLine({
    required this.position,
    required this.duration,
    required this.trackColor,
    required this.color,
  });

  @override
  State<_MiniProgressLine> createState() => _MiniProgressLineState();
}

class _MiniProgressLineState extends State<_MiniProgressLine> {
  /// Progress in 1/400ths, roughly one logical pixel on a phone.
  static const int _steps = 400;

  late final ValueNotifier<int> _step = ValueNotifier(_currentStep());

  int _currentStep() {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (widget.position.value.inMilliseconds * _steps ~/ total)
        .clamp(0, _steps);
  }

  void _update() => _step.value = _currentStep();

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_update);
  }

  @override
  void didUpdateWidget(covariant _MiniProgressLine old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_update);
      widget.position.addListener(_update);
    }
    _update();
  }

  @override
  void dispose() {
    widget.position.removeListener(_update);
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(double.infinity, 2),
        painter: _MiniProgressPainter(_step, widget.trackColor, widget.color),
      ),
    );
  }
}

class _MiniProgressPainter extends CustomPainter {
  final ValueListenable<int> step;
  final Color trackColor;
  final Color color;

  _MiniProgressPainter(this.step, this.trackColor, this.color)
      : super(repaint: step);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = trackColor);
    final width = size.width * step.value / _MiniProgressLineState._steps;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_MiniProgressPainter old) =>
      old.step != step || old.trackColor != trackColor || old.color != color;
}

class _MobileMiniPlayerBar extends ConsumerWidget {
  const _MobileMiniPlayerBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isBuffering = ref.watch(playerProvider.select((s) => s.isBuffering));
    final loadingStatus =
        ref.watch(playerProvider.select((s) => s.loadingStatus));
    final inAppGlobalLyricBar =
        ref.watch(settingsProvider.select((s) => s.enableInAppGlobalLyricBar));
    final lyrics = ref.watch(playerProvider.select((s) => s.lyrics));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final playerNotifier = ref.read(playerProvider.notifier);

    if (song == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: GestureDetector(
        onTap: () =>
            ref.read(navigationProvider.notifier).toggleLyricsOverlay(true),
        onHorizontalDragEnd: (details) {
          final vx = details.primaryVelocity ?? 0;
          if (vx < -280) {
            ref.read(playerProvider.notifier).next();
          } else if (vx > 280) {
            ref.read(playerProvider.notifier).previous();
          }
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.42 : 0.14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AdaptiveFrostedBlur(
              sigma: 24,
              persistent: true,
              fallbackColor:
                  p.topBarBg.withValues(alpha: p.isDark ? 0.94 : 0.97),
              child: Container(
                color: p.topBarBg.withValues(alpha: p.isDark ? 0.88 : 0.92),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                      child: Row(
                        children: [
                          AlbumArt(
                            url: song.coverUrl,
                            size: 42,
                            borderRadius: 8,
                            gapless: true,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  song.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                ValueListenableBuilder<int>(
                                  valueListenable:
                                      playerNotifier.activeLyricIndexNotifier,
                                  builder: (context, idx, _) {
                                    final lyricLine = (inAppGlobalLyricBar &&
                                            lyrics.isNotEmpty &&
                                            idx >= 0 &&
                                            idx < lyrics.length)
                                        ? lyrics[idx].text
                                        : '';
                                    final subtitleText = loadingStatus ??
                                        (lyricLine.isNotEmpty
                                            ? '♪ $lyricLine'
                                            : song.artistNames);
                                    final highlight = loadingStatus != null ||
                                        lyricLine.isNotEmpty;
                                    return Text(
                                      subtitleText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: highlight
                                            ? p.accent
                                            : p.textSecondary,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          if (isBuffering)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10),
                              child: CupertinoActivityIndicator(radius: 9),
                            )
                          else
                            IconButton(
                              onPressed: () => ref
                                  .read(playerProvider.notifier)
                                  .togglePlayPause(),
                              icon: Icon(
                                isPlaying
                                    ? CupertinoIcons.pause_fill
                                    : CupertinoIcons.play_fill,
                                size: 22,
                                color: p.textPrimary,
                              ),
                            ),
                          IconButton(
                            onPressed: () =>
                                ref.read(playerProvider.notifier).next(),
                            icon: Icon(
                              CupertinoIcons.forward_fill,
                              size: 20,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _MiniProgressLine(
                      position: playerNotifier.positionNotifier,
                      duration: duration,
                      trackColor: p.divider,
                      color: p.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IosBottomTabBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final ValueChanged<int> onDoubleTap;

  const _IosBottomTabBar({
    required this.currentIndex,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  State<_IosBottomTabBar> createState() => _IosBottomTabBarState();
}

class _IosBottomTabBarState extends State<_IosBottomTabBar> {
  int? _lastTappedIndex;
  DateTime? _lastTapTime;

  void _handleTabTap(int index) {
    final now = DateTime.now();
    final isDoubleTap = _lastTappedIndex == index &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= const Duration(milliseconds: 350);
    if (isDoubleTap) {
      _lastTappedIndex = null;
      _lastTapTime = null;
      widget.onDoubleTap(index);
    } else {
      _lastTappedIndex = index;
      _lastTapTime = now;
      widget.onTap(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const items = [
      (icon: CupertinoIcons.play_circle_fill, label: '现在就听'),
      (icon: CupertinoIcons.square_grid_2x2_fill, label: '浏览'),
      (icon: CupertinoIcons.music_albums_fill, label: '资料库'),
      (icon: CupertinoIcons.search, label: '搜索'),
    ];

    return AdaptiveFrostedBlur(
      sigma: 24,
      persistent: true,
      fallbackColor: p.sidebarBg.withValues(alpha: p.isDark ? 0.95 : 0.98),
      child: Container(
        decoration: BoxDecoration(
          color: p.sidebarBg.withValues(alpha: p.isDark ? 0.88 : 0.94),
          border: Border(top: BorderSide(color: p.divider)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _handleTabTap(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            items[i].icon,
                            size: 22,
                            color: i == widget.currentIndex
                                ? p.accent
                                : p.textSecondary,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            items[i].label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: i == widget.currentIndex
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: i == widget.currentIndex
                                  ? p.accent
                                  : p.textSecondary,
                            ),
                          ),
                        ],
                      ),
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

/// Animated iOS-style bottom sheet overlay used for Now Playing and Queue.
class _SlideSheetOverlay extends StatefulWidget {
  final bool visible;
  final VoidCallback onDismiss;
  final double scrimMaxAlpha;
  final bool dismissOnScrimTap;
  final bool enableDragDismiss;
  final double? heightFactor;
  final double startCornerRadius;
  final double endCornerRadius;
  final ValueChanged<bool>? onFullyOpenChanged;
  final Widget child;

  const _SlideSheetOverlay({
    required this.visible,
    required this.onDismiss,
    required this.child,
    this.scrimMaxAlpha = 0.45,
    this.dismissOnScrimTap = false,
    this.enableDragDismiss = false,
    this.heightFactor,
    this.startCornerRadius = 24,
    this.endCornerRadius = 0,
    this.onFullyOpenChanged,
  });

  @override
  State<_SlideSheetOverlay> createState() => _SlideSheetOverlayState();
}

class _SlideSheetOverlayState extends State<_SlideSheetOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isOpening = true;
  bool _useLinearCurve = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      reverseDuration: const Duration(milliseconds: 300),
      value: widget.visible ? 1.0 : 0.0,
    );
    _controller.addStatusListener((status) {
      widget.onFullyOpenChanged?.call(status == AnimationStatus.completed);
      if (status == AnimationStatus.dismissed ||
          status == AnimationStatus.completed) {
        _useLinearCurve = false;
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void didUpdateWidget(covariant _SlideSheetOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _useLinearCurve = false;
        _isOpening = true;
        _controller.forward();
      } else {
        _isOpening = false;
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _curvedValue {
    final v = _controller.value;
    if (_useLinearCurve) return v;
    return _isOpening
        ? Curves.easeOutQuart.transform(v)
        : 1.0 - Curves.easeOutCubic.transform(1.0 - v);
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details, double dragRange) {
    if (!widget.enableDragDismiss || !widget.visible) return;
    final delta = details.primaryDelta ?? 0;
    if (_controller.value >= 1.0 && delta <= 0) return;
    if (!_useLinearCurve) {
      _useLinearCurve = true;
    }
    _controller.value = (_controller.value - delta / dragRange).clamp(0.0, 1.0);
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (!widget.enableDragDismiss || !widget.visible || !_useLinearCurve) {
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    if (velocity > 420 || _controller.value < 0.78) {
      widget.onDismiss();
    } else {
      _controller.animateTo(
        1.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _controller.isDismissed) {
      return const IgnorePointer(ignoring: true, child: SizedBox.shrink());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final sheetHeight = widget.heightFactor != null
            ? constraints.maxHeight * widget.heightFactor!
            : constraints.maxHeight;
        final dragRange = math.max(240.0, sheetHeight);

        return IgnorePointer(
          ignoring: !widget.visible,
          child: AnimatedBuilder(
            animation: _controller,
            // Sliding the sheet only moves this layer.
            child: RepaintBoundary(child: widget.child),
            builder: (context, child) {
              final t = _curvedValue.clamp(0.0, 1.0);
              final radius = lerpDouble(
                widget.startCornerRadius,
                widget.endCornerRadius,
                t,
              )!;

              Widget sheet = ClipRRect(
                clipBehavior: radius < 0.5 ? Clip.none : Clip.antiAlias,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(radius),
                ),
                child: child,
              );

              if (widget.heightFactor != null) {
                sheet = SizedBox(
                  height: sheetHeight,
                  width: double.infinity,
                  child: sheet,
                );
              }

              if (widget.enableDragDismiss) {
                sheet = GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragUpdate: (d) =>
                      _handleVerticalDragUpdate(d, dragRange),
                  onVerticalDragEnd: _handleVerticalDragEnd,
                  child: sheet,
                );
              }

              final scrim = ColoredBox(
                color: Colors.black.withValues(
                  alpha: widget.scrimMaxAlpha * t,
                ),
              );

              return Stack(
                fit: StackFit.expand,
                children: [
                  if (widget.dismissOnScrimTap)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onDismiss,
                      child: scrim,
                    )
                  else
                    IgnorePointer(child: scrim),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionalTranslation(
                      translation: Offset(0, 1.0 - t),
                      child: sheet,
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
