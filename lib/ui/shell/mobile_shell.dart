import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/system/android_system_service.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/queue_source.dart';
import '../../providers/recommend_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../pages/artist_detail_page.dart';
import '../pages/browse_page.dart';
import '../pages/cloud_drive_page.dart';
import '../pages/created_playlists_page.dart';
import '../pages/local_music_page.dart';
import '../pages/login_dialog.dart';
import '../pages/lyrics_overlay.dart';
import '../pages/mobile_home_page.dart';
import '../pages/mobile_library_home_page.dart';
import '../pages/playlist_detail_page.dart';
import '../pages/recent_played_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/subscribed_collections_page.dart';
import '../pages/taste_page.dart';
import '../widgets/album_art.dart';
import '../widgets/cover_tint.dart';
import '../widgets/desktop_lyrics_customizer.dart';
import '../widgets/page_backdrop.dart';
import '../widgets/platform_badge.dart';
import '../widgets/queue_drawer.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/smooth_page_switcher.dart';
import '../widgets/song_swiper.dart';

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

  void _leaveApp() {
    if (Platform.isAndroid) {
      // Finishing the activity would tear down the engine that drives playback.
      unawaited(AndroidAudioService.instance.moveTaskToBack());
      return;
    }
    SystemNavigator.pop();
  }

  static const List<AppSection> _tabs = [
    AppSection.listenNow,
    AppSection.browse,
    AppSection.libraryHome,
    AppSection.search,
  ];

  void _onSelectTab(int index) {
    final nav = ref.read(navigationProvider);
    if (nav.section == _tabs[index] && !nav.canGoBack) _scrollToTop();
    ref.read(navigationProvider.notifier).selectTab(_tabs[index]);
  }

  void _scrollToTop() {
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null || !controller.hasClients) return;
    for (final position in controller.positions) {
      unawaited(
        position.animateTo(
          0,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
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
          .playQueue(
            current.dailySongs,
            source: QueueSource.mix(SongMix.daily),
          );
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
            .playQueue(
              data.dailySongs,
              source: QueueSource.mix(SongMix.daily),
            );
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
      nav.selectedMix,
      nav.selectedTaste,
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
      AppSection.listenNow => const MobileHomePage(),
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
      AppSection.mix => nav.selectedMix != null
          ? SongMixPage(mixKey: nav.selectedMix!)
          : const MobileHomePage(),
      AppSection.taste => nav.selectedTaste != null
          ? TastePage(taste: nav.selectedTaste!)
          : const BrowsePage(),
    };
    return RouteStorageScope(
      routeKey: 'r${nav.routeId}',
      child: PageBackdrop(child: page),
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

    final tabIndex = math.max(0, _tabs.indexOf(nav.rootSection));
    final onlyPlatform =
        ref.watch(settingsProvider.select((s) => s.aggregationMode))
            ? null
            : ref.watch(effectivePlatformProvider);

    // Uncover in the same frame the sheet starts to close.
    if (!nav.showLyricsOverlay) _playerCoversShell = false;
    final covered = _playerCoversShell;

    final shell = PopScope(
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
        _leaveApp();
      },
      child: Scaffold(
        backgroundColor: p.windowBg,
        body: Stack(
          children: [
            Positioned.fill(
              child: _CoveredWhen(
                covered: covered,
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

            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _CoveredWhen(
                covered: covered,
                // Keeps the bars in their own layer: lists scroll beneath them
                // without re-recording their paint commands.
                child: RepaintBoundary(
                  child: Stack(
                    children: [
                      // Lets the page fade out behind the floating bars.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  p.windowBg.withValues(alpha: 0),
                                  p.windowBg.withValues(alpha: 0.92),
                                ],
                                stops: const [0, 0.6],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Pages leave a fixed room for the bars.
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.4,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 26),
                            if (hasSong) const _MobileMiniPlayerBar(),
                            _FloatingTabBar(
                              currentIndex: tabIndex,
                              onTap: _onSelectTab,
                              onDoubleTap: _onDoubleTapTab,
                            ),
                          ],
                        ),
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
                // The player is dark in both themes.
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: AppleMusicTheme.systemBars(Brightness.dark),
                  child: const LyricsOverlay(),
                ),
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
                startCornerRadius: 26,
                endCornerRadius: 26,
                child: const QueueDrawer(),
              ),
            ),
          ],
        ),
      ),
    );
    return PlatformBadgeScope(onlyPlatform: onlyPlatform, child: shell);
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

/// Playback progress around the play button of the mini player.
///
/// The position changes several times per second but moves the ring by less
/// than a pixel, so it repaints when there is something to see and not before.
class _MiniProgressRing extends StatefulWidget {
  final ValueListenable<Duration> position;
  final Duration duration;
  final Color trackColor;
  final Color color;

  const _MiniProgressRing({
    required this.position,
    required this.duration,
    required this.trackColor,
    required this.color,
  });

  @override
  State<_MiniProgressRing> createState() => _MiniProgressRingState();
}

class _MiniProgressRingState extends State<_MiniProgressRing> {
  /// About one physical pixel on the ring, so no step is too small to see.
  static const int _steps = 280;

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
  void didUpdateWidget(covariant _MiniProgressRing old) {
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
        size: const Size.square(28),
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
    final ring = (Offset.zero & size).deflate(1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(ring, paint..color = trackColor);
    if (step.value > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        2 * math.pi * step.value / _MiniProgressRingState._steps,
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniProgressPainter old) =>
      old.step != step || old.trackColor != trackColor || old.color != color;
}

/// As high as the bar is at its lowest, and not any higher.
final ButtonStyle _miniButtonStyle = IconButton.styleFrom(
  fixedSize: const Size(42, 46),
  minimumSize: Size.zero,
  padding: EdgeInsets.zero,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class _MobileMiniPlayerBar extends ConsumerWidget {
  const _MobileMiniPlayerBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    final index = ref.watch(playerProvider.select((s) => s.currentIndex));
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isBuffering = ref.watch(playerProvider.select((s) => s.isBuffering));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    // Two lines need a taller bar.
    final isTall =
        ref.watch(settingsProvider.select((s) => s.miniPlayerLyrics));
    final player = ref.read(playerProvider.notifier);
    final navigation = ref.read(navigationProvider.notifier);

    if (song == null) return const SizedBox.shrink();

    // The bar takes on a little of the cover's colour.
    final tint = ref.watch(coverTintProvider(song.coverUrl)).value;
    final background = tint == null
        ? p.barBg
        : Color.lerp(
            p.barBg,
            tint.backdrop(dark: p.isDark),
            p.isDark ? 0.62 : 0.5,
          )!;

    // The queue goes round, in both directions.
    int? neighbour(int step) => queue.length < 2 || index < 0
        ? null
        : (index + step) % queue.length;
    final previous = neighbour(-1);
    final next = neighbour(1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: GestureDetector(
        onTap: () => navigation.toggleLyricsOverlay(true),
        child: _FloatingBar(
          radius: 29,
          color: background,
          child: Padding(
            padding: EdgeInsets.only(left: isTall ? 8 : 5, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: SongSwiper(
                    song: song,
                    index: index,
                    previous: previous == null ? null : queue[previous],
                    next: next == null ? null : queue[next],
                    onPrevious: () =>
                        unawaited(player.jumpToIndex(previous ?? index)),
                    onNext: () => unawaited(player.jumpToIndex(next ?? index)),
                    builder: (song, {required isCurrent}) =>
                        _MiniSong(song: song, isCurrent: isCurrent),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: isPlaying ? '暂停' : '播放',
                  onPressed: () => player.togglePlayPause(),
                  style: _miniButtonStyle,
                  icon: Stack(
                    alignment: Alignment.center,
                    children: [
                      _MiniProgressRing(
                        position: player.positionNotifier,
                        duration: duration,
                        trackColor: p.textPrimary.withValues(alpha: 0.16),
                        color: p.accent,
                      ),
                      if (isBuffering)
                        const CupertinoActivityIndicator(radius: 6)
                      else
                        Padding(
                          // The triangle only looks centred off-centre.
                          padding: EdgeInsets.only(left: isPlaying ? 0 : 2),
                          child: Icon(
                            isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            size: 13,
                            color: p.textPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '待播清单',
                  onPressed: () => navigation.toggleQueueDrawer(true),
                  style: _miniButtonStyle,
                  icon: Icon(
                    Icons.queue_music_rounded,
                    size: 24,
                    color: p.textPrimary,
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

/// Cover and name of a song in the bar at the bottom.
class _MiniSong extends ConsumerWidget {
  final SongItem song;
  final bool isCurrent;

  const _MiniSong({required this.song, required this.isCurrent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final showLyrics =
        ref.watch(settingsProvider.select((s) => s.miniPlayerLyrics));
    final status = isCurrent
        ? ref.watch(playerProvider.select((s) => s.loadingStatus))
        : null;
    final secondary = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w400,
      // Readable on every cover colour.
      color: p.textPrimary.withValues(alpha: 0.65),
    );
    final name = Text.rich(
      TextSpan(
        text: song.name,
        children: [
          TextSpan(
            text: '  ·  ${status ?? song.artistNames}',
            style: secondary,
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: p.textPrimary,
      ),
    );
    return Row(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: showLyrics ? 7 : 5),
          child: AlbumArt(
            url: song.coverUrl,
            size: showLyrics ? 42 : 36,
            borderRadius: 21,
            gapless: isCurrent,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: !showLyrics
              ? name
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    name,
                    if (isCurrent) _MiniLyric(style: secondary),
                  ],
                ),
        ),
      ],
    );
  }
}

class _MiniLyric extends ConsumerWidget {
  final TextStyle style;

  const _MiniLyric({required this.style});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(playerProvider.select((s) => s.lyrics));
    if (lyrics.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable:
          ref.read(playerProvider.notifier).activeLyricIndexNotifier,
      builder: (context, index, _) => Text(
        index >= 0 && index < lyrics.length ? lyrics[index].text : '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// Rounded bar that hovers above the page.
class _FloatingBar extends StatelessWidget {
  final double radius;
  final Color color;
  final Widget child;

  const _FloatingBar({
    required this.radius,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.45 : 0.10),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(color: color),
          foregroundDecoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: p.barEdge, width: 0.6),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _FloatingTabBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final ValueChanged<int> onDoubleTap;

  const _FloatingTabBar({
    required this.currentIndex,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  State<_FloatingTabBar> createState() => _FloatingTabBarState();
}

class _FloatingTabBarState extends State<_FloatingTabBar> {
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
      (icon: CupertinoIcons.house_fill, label: '主页'),
      (icon: CupertinoIcons.square_grid_2x2_fill, label: '新发现'),
      (icon: CupertinoIcons.music_albums_fill, label: '资料库'),
      (icon: CupertinoIcons.search, label: '搜索'),
    ];

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, math.max(10, bottomInset)),
      child: _FloatingBar(
        radius: 31,
        color: p.barBg,
        child: SizedBox(
          height: 62,
          child: Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment(
                  widget.currentIndex * 2 / (items.length - 1) - 1,
                  0,
                ),
                child: FractionallySizedBox(
                  widthFactor: 1 / items.length,
                  child: Container(
                    margin: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: p.isDark ? 0.18 : 0.12),
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, item) in items.indexed)
                    Expanded(
                      child: _TabItem(
                        icon: item.icon,
                        label: item.label,
                        selected: i == widget.currentIndex,
                        onTap: () => _handleTabTap(i),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.accent : p.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 23, color: color),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: color,
            ),
          ),
        ],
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
