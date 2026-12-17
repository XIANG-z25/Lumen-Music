import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/queue_source.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/adaptive_blur.dart';
import '../widgets/album_art.dart';
import '../widgets/artist_links.dart';
import '../widgets/blurred_artwork.dart';
import '../widgets/platform_badge.dart';
import '../widgets/save_actions.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/vinyl_record.dart';
import 'login_dialog.dart';

class LyricsOverlay extends ConsumerStatefulWidget {
  const LyricsOverlay({super.key});

  @override
  ConsumerState<LyricsOverlay> createState() => _LyricsOverlayState();
}

class _LyricsOverlayState extends ConsumerState<LyricsOverlay> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastActiveIndex = -1;
  Object? _lastLyricsIdentity;
  bool _lastShowTranslation = true;
  double _lastFontScale = 1.0;
  DateTime _lastManualScrollAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _showLyricsMobile = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _resetLyricScrollTracking() {
    _lastActiveIndex = -1;
    _lineKeys.clear();
  }

  GlobalKey _keyForLine(int index) =>
      _lineKeys.putIfAbsent(index, GlobalKey.new);

  void _scrollToActiveLine(
    int activeIndex,
    List<LyricLine> lyrics, {
    required bool showTranslation,
    required double fontScale,
    bool force = false,
    int convergenceHopsLeft = 3,
  }) {
    if (activeIndex < 0 || activeIndex >= lyrics.length) return;
    if (!force && activeIndex == _lastActiveIndex) return;
    final now = DateTime.now();
    if (!force &&
        _lastActiveIndex != -1 &&
        now.difference(_lastManualScrollAt).inMilliseconds < 2200) {
      return;
    }
    if (!_scrollController.hasClients) return;

    final isInitialPosition = _lastActiveIndex == -1;
    _lastActiveIndex = activeIndex;

    final pos = _scrollController.position;
    final ctx = _lineKeys[activeIndex]?.currentContext;
    if (ctx != null) {
      final ro = ctx.findRenderObject();
      if (ro != null && ro.attached) {
        final viewport = RenderAbstractViewport.maybeOf(ro);
        if (viewport != null) {
          final target = viewport
              .getOffsetToReveal(ro, 0.5)
              .offset
              .clamp(pos.minScrollExtent, pos.maxScrollExtent);
          if ((target - _scrollController.offset).abs() > 1.5) {
            if (isInitialPosition) {
              _scrollController.jumpTo(target);
            } else {
              _scrollController.animateTo(
                target,
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
              );
            }
          }
          // Line heights do not depend on the active state, so this offset is
          // final and needs no correction once the highlight animation ends.
          return;
        }
      }
    }

    if (convergenceHopsLeft <= 0) return;

    // Target widget is off-screen (not built yet by ListView.builder):
    // measure currently mounted items if possible, otherwise estimate cumulative
    // height, jump/scroll closer, then converge with exact getOffsetToReveal.
    double? estTarget;
    int? minMounted;
    int? maxMounted;
    double? minTopY;
    double? maxBottomY;
    final mountedEntries = <({int idx, double height})>[];
    for (final entry in _lineKeys.entries) {
      final c = entry.value.currentContext;
      if (c == null) continue;
      final r = c.findRenderObject();
      if (r is! RenderBox || !r.attached || !r.hasSize) continue;
      mountedEntries.add((idx: entry.key, height: r.size.height));
      if (minMounted == null || entry.key < minMounted) {
        minMounted = entry.key;
        final vp = RenderAbstractViewport.maybeOf(r);
        if (vp != null) {
          minTopY = vp.getOffsetToReveal(r, 0.0).offset;
        }
      }
      if (maxMounted == null || entry.key > maxMounted) {
        maxMounted = entry.key;
        final vp = RenderAbstractViewport.maybeOf(r);
        if (vp != null) {
          maxBottomY = vp.getOffsetToReveal(r, 1.0).offset;
        }
      }
    }

    if (mountedEntries.isNotEmpty && minMounted != null && maxMounted != null) {
      final avgHeight = mountedEntries
              .map((e) => e.height)
              .reduce((a, b) => a + b) /
          mountedEntries.length;
      if (activeIndex > maxMounted && maxBottomY != null) {
        final deltaItems = activeIndex - maxMounted;
        estTarget = maxBottomY +
            pos.viewportDimension * 0.5 +
            (deltaItems - 0.5) * avgHeight;
      } else if (activeIndex < minMounted && minTopY != null) {
        final deltaItems = minMounted - activeIndex;
        estTarget = minTopY -
            (deltaItems - 0.5) * avgHeight -
            pos.viewportDimension * 0.5;
      }
    }

    if (estTarget == null) {
      final verticalPad = math.max(100.0, (pos.viewportDimension - 64.0) * 0.5);
      double approxY = verticalPad;
      for (var i = 0; i < activeIndex && i < lyrics.length; i++) {
        final line = lyrics[i];
        final hasTrans =
            showTranslation && (line.translation?.trim().isNotEmpty ?? false);
        approxY += (hasTrans ? 82.0 : 56.0) * fontScale;
      }
      estTarget = approxY + 28.0 * fontScale - pos.viewportDimension * 0.5;
    }

    final clampedTarget = estTarget.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (isInitialPosition) {
      _scrollController.jumpTo(clampedTarget);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToActiveLine(
          activeIndex,
          lyrics,
          showTranslation: showTranslation,
          fontScale: fontScale,
          force: true,
          convergenceHopsLeft: convergenceHopsLeft - 1,
        );
      });
    } else {
      _scrollController
          .animateTo(
            clampedTarget,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          )
          .then((_) {
        if (!mounted) return;
        final currentIdx =
            ref.read(playerProvider.notifier).activeLyricIndexNotifier.value;
        if (currentIdx == activeIndex) {
          _scrollToActiveLine(
            activeIndex,
            lyrics,
            showTranslation: showTranslation,
            fontScale: fontScale,
            force: true,
            convergenceHopsLeft: convergenceHopsLeft - 1,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final song = ref.watch(playerProvider.select((s) => s.currentSong));

    return Material(
      color: AppleMusicColors.windowBg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (Platform.isAndroid || Platform.isIOS)
            BlurredArtworkBackground(url: song?.coverUrl ?? '')
          else
            RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (song != null &&
                      (song.coverUrl.trim().startsWith('http://') ||
                          song.coverUrl.trim().startsWith('https://')))
                    Builder(
                      builder: (context) {
                        final resolved = NeteaseNetworkImage.resolveArtworkUrl(
                          song.coverUrl,
                          targetPx: 400,
                        );
                        return Image(
                          image: NeteaseNetworkImage(
                            resolved.primary,
                            fallbackUrl: resolved.fallback,
                          ),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        );
                      },
                    ),
                  AdaptiveFrostedBlur(
                    sigma: 80,
                    androidMaxSigma: 36,
                    fallbackColor: Colors.black.withValues(alpha: 0.84),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.55),
                            Colors.black.withValues(alpha: 0.78),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                if (MediaQuery.sizeOf(context).width < 720)
                  _MobileTopBar(song: song)
                else
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      16,
                      24,
                      8,
                    ),
                    child: Row(
                      children: [
                        const Spacer(),
                        IconButton(
                          tooltip: '收起歌词视图',
                          onPressed: () => ref
                              .read(navigationProvider.notifier)
                              .toggleLyricsOverlay(false),
                          icon: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.chevron_down,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: song == null
                      ? const Center(
                          child: Text(
                            '暂无正在播放的歌曲',
                            style: TextStyle(
                              fontSize: 18,
                              color: AppleMusicColors.textSecondary,
                            ),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            if (constraints.maxWidth < 720) {
                              return _buildMobilePortraitView(
                                context,
                                p,
                                song,
                                constraints,
                              );
                            }
                            return _buildDesktopWideView(
                              context,
                              p,
                              song,
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLikeButton(
    BuildContext context,
    ThemePalette p,
    SongItem song, {
    double size = 24,
  }) {
    return Consumer(
      builder: (context, ref, _) {
        final isPlatformLoggedIn = song.isLocal
            ? false
            : ref.watch(
                authProvider.select((a) => a.isPlatformLoggedIn(song.platform)),
              );
        final isLiked = song.isLocal
            ? false
            : ref.watch(authProvider.select((a) => a.isSongLiked(song)));
        return Tooltip(
          message: song.isLocal
              ? '本地歌曲'
              : (isPlatformLoggedIn
                  ? (isLiked ? '取消喜欢' : '添加到「我喜欢的音乐」')
                  : '登录${song.platform.label}后添加到「我喜欢的音乐」'),
          child: IconButton(
            onPressed: song.isLocal
                ? null
                : () async {
                    if (!isPlatformLoggedIn) {
                      await showDialog<bool>(
                        context: context,
                        builder: (_) =>
                            LoginDialog(initialPlatform: song.platform),
                      );
                      return;
                    }
                    final res = await ref
                        .read(authProvider.notifier)
                        .toggleLikeSong(song);
                    if (context.mounted) {
                      showAppToast(context, res.message);
                    }
                  },
            icon: Icon(
              isLiked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              size: size,
              color: isLiked ? p.accent : Colors.white70,
            ),
          ),
        );
      },
    );
  }

  Widget _buildProgressSlider() =>
      const RepaintBoundary(child: _ProgressSlider());

  Widget _buildTransportRow() {
    return Consumer(
      builder: (context, ref, _) {
        final isPlaying =
            ref.watch(playerProvider.select((s) => s.isPlaying));
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              tooltip: '上一首',
              onPressed: () => ref.read(playerProvider.notifier).previous(),
              icon: const Icon(
                CupertinoIcons.backward_fill,
                size: 34,
                color: Colors.white,
              ),
            ),
            IconButton(
              tooltip: isPlaying ? '暂停' : '播放',
              onPressed: () =>
                  ref.read(playerProvider.notifier).togglePlayPause(),
              icon: Icon(
                isPlaying
                    ? CupertinoIcons.pause_fill
                    : CupertinoIcons.play_fill,
                size: 50,
                color: Colors.white,
              ),
            ),
            IconButton(
              tooltip: '下一首',
              onPressed: () => ref.read(playerProvider.notifier).next(),
              icon: const Icon(
                CupertinoIcons.forward_fill,
                size: 34,
                color: Colors.white,
              ),
            ),
          ],
        );
      },
    );
  }

  static Future<void> _showMobileQualitySheet(
    BuildContext context,
    WidgetRef ref,
    AudioQuality preferredQuality,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        return Material(
          color: p.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '切换播放音质',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final q in AudioQuality.values.reversed)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      title: Text(
                        '${q.label} · ${q.subtitle}',
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                      trailing: preferredQuality == q
                          ? Icon(CupertinoIcons.checkmark, color: p.accent)
                          : null,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        ref
                            .read(playerProvider.notifier)
                            .setPreferredQuality(q);
                      },
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static IconData _audioOutputIcon(AudioOutputKind kind) => switch (kind) {
        AudioOutputKind.speaker => CupertinoIcons.speaker_2_fill,
        AudioOutputKind.headphone => CupertinoIcons.headphones,
        AudioOutputKind.bluetooth => Icons.bluetooth_audio_rounded,
        AudioOutputKind.auto || AudioOutputKind.other =>
          CupertinoIcons.speaker_2_fill,
      };

  static String _channelChipLabel(AudioOutputKind kind, String? label) {
    if (kind == AudioOutputKind.speaker) {
      return Platform.isAndroid ? '手机' : '扬声器';
    }
    if (label != null && label.trim().isNotEmpty) {
      return label.trim();
    }
    return kind.shortLabel;
  }

  Future<void> _showAudioChannelSheet(BuildContext context) async {
    await ref.read(playerProvider.notifier).refreshAudioOutputDevices();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final p = ctx.palette;
            final devices = sheetRef.watch(
              playerProvider.select((s) => s.audioOutputDevices),
            );
            final displayList = devices.isNotEmpty
                ? devices
                : const [
                    AudioOutputDevice(
                      id: 'auto',
                      name: '自动（跟随系统默认）',
                      kind: AudioOutputKind.auto,
                      isActive: true,
                    ),
                  ];

            return Material(
              color: p.surfaceCard,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '播放渠道',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: '刷新输出设备',
                            onPressed: () => sheetRef
                                .read(playerProvider.notifier)
                                .refreshAudioOutputDevices(),
                            icon: Icon(
                              CupertinoIcons.refresh,
                              size: 18,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final dev in displayList)
                              ListTile(
                                enabled: dev.isConnected,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                leading: Icon(
                                  _audioOutputIcon(dev.kind),
                                  size: 20,
                                  color: dev.isActive
                                      ? p.accent
                                      : (dev.isConnected
                                          ? p.textPrimary
                                          : p.textTertiary),
                                ),
                                title: Text(
                                  dev.name,
                                  style: TextStyle(
                                    fontWeight: dev.isActive
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: dev.isConnected
                                        ? p.textPrimary
                                        : p.textTertiary,
                                  ),
                                ),
                                trailing: dev.isActive
                                    ? Icon(
                                        CupertinoIcons.checkmark,
                                        color: p.accent,
                                      )
                                    : null,
                                onTap: !dev.isConnected
                                    ? null
                                    : () async {
                                        Navigator.of(sheetCtx).pop();
                                        final msg = await ref
                                            .read(playerProvider.notifier)
                                            .setAudioOutputDevice(dev);
                                        if (context.mounted && msg != null) {
                                          showAppToast(context, msg);
                                        }
                                      },
                              ),
                          ],
                        ),
                      ),
                      if (Platform.isAndroid) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.of(sheetCtx).pop();
                              await ref
                                  .read(playerProvider.notifier)
                                  .openSystemAudioOutputSwitcher();
                            },
                            icon: Icon(
                              CupertinoIcons.slider_horizontal_3,
                              size: 16,
                              color: p.accent,
                            ),
                            label: Text(
                              '打开系统音频输出切换面板',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: p.accent,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: p.accent.withValues(alpha: 0.45),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildQualityAndChannelPills(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final preferredQuality = ref.watch(
          playerProvider.select((s) => s.preferredQuality),
        );
        final actualQualityLabel = ref.watch(
          playerProvider.select((s) => s.actualQualityLabel),
        );
        final channelKind = ref.watch(
          playerProvider.select((s) => s.selectedAudioDeviceKind),
        );
        final channelLabel = ref.watch(
          playerProvider.select((s) => s.selectedAudioDeviceLabel),
        );
        final pillText = _channelChipLabel(channelKind, channelLabel);

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () =>
                  _showMobileQualitySheet(context, ref, preferredQuality),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  actualQualityLabel ?? preferredQuality.label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: '选择播放渠道（手机/耳机/输出设备）',
              child: GestureDetector(
                onTap: () => _showAudioChannelSheet(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _audioOutputIcon(channelKind),
                        size: 12.5,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        pillText,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAnimatedArtwork({
    required String url,
    required double size,
    required double borderRadius,
    required double pausedScale,
  }) {
    return Consumer(
      builder: (context, ref, _) {
        final isPlaying =
            ref.watch(playerProvider.select((s) => s.isPlaying));
        return AnimatedScale(
          scale: isPlaying ? 1.0 : pausedScale,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          child: AlbumArt(
            url: url,
            size: size,
            borderRadius: borderRadius,
            withShadow: true,
            gapless: true,
          ),
        );
      },
    );
  }

  void _toggleLyrics() => setState(() {
        _showLyricsMobile = !_showLyricsMobile;
        if (_showLyricsMobile) _resetLyricScrollTracking();
      });

  Widget _buildMobilePortraitView(
    BuildContext context,
    ThemePalette p,
    SongItem song,
    BoxConstraints constraints,
  ) {
    final isCompactWindow = constraints.maxHeight < 540;
    final gap = isCompactWindow ? 2.0 : 10.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompactWindow ? 18 : 24,
        0,
        isCompactWindow ? 18 : 24,
        isCompactWindow ? 4 : 10,
      ),
      child: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _showLyricsMobile
                  ? KeyedSubtree(
                      key: const ValueKey('mobile-lyrics-view'),
                      child: _buildLyricsList(scaleFactor: 0.88),
                    )
                  : GestureDetector(
                      key: const ValueKey('mobile-cover-view'),
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleLyrics,
                      onHorizontalDragEnd: (details) {
                        final velocity = details.primaryVelocity ?? 0;
                        final player = ref.read(playerProvider.notifier);
                        if (velocity < -280) unawaited(player.next());
                        if (velocity > 280) unawaited(player.previous());
                      },
                      child: _buildMobileCover(song),
                    ),
            ),
          ),
          SizedBox(height: gap),
          _buildMobileTitleRow(context, p, song, isCompactWindow),
          SizedBox(height: isCompactWindow ? 2 : 12),
          const RepaintBoundary(child: _ProgressSlider(slim: true)),
          SizedBox(height: gap),
          _buildMobileTransport(),
          SizedBox(height: gap),
          _buildMobileTools(context, p, song),
        ],
      ),
    );
  }

  Widget _buildMobileCover(SongItem song) {
    return LayoutBuilder(
      builder: (context, box) => Center(
        child: Consumer(
          builder: (context, ref, _) {
            final vinyl = ref.watch(
              settingsProvider.select((s) => s.vinylPlayer),
            );
            if (!vinyl) {
              return _buildAnimatedArtwork(
                url: song.coverUrl,
                size: math
                    .min(box.maxWidth - 4, box.maxHeight * 0.92)
                    .clamp(60.0, 420.0),
                borderRadius: 18,
                pausedScale: 0.84,
              );
            }
            return VinylRecord(
              url: song.coverUrl,
              isPlaying: ref.watch(playerProvider.select((s) => s.isPlaying)),
              size: math
                  .min(box.maxWidth, box.maxHeight / VinylRecord.aspect)
                  .clamp(60.0, 420.0),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMobileTitleRow(
    BuildContext context,
    ThemePalette p,
    SongItem song,
    bool isCompactWindow,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isCompactWindow ? 17 : 21,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (!song.isLocal &&
                      PlatformBadgeScope.shows(context, song.platform)) ...[
                    const SizedBox(width: 8),
                    PlatformBadge(
                      platform: song.platform,
                      compact: true,
                      solid: true,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              ArtistLinksText(
                artists: song.artists,
                fallbackText: song.artistNames,
                style: TextStyle(
                  fontSize: isCompactWindow ? 13 : 15,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
                onArtistTap: song.isLocal
                    ? null
                    : (artist) => ref
                        .read(navigationProvider.notifier)
                        .openArtistItem(artist),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _buildLikeButton(context, p, song, size: 27),
        IconButton(
          tooltip: '收藏到歌单',
          onPressed: song.isLocal
              ? null
              : () => showSaveSongsSheet(
                    context,
                    ref,
                    songs: [song],
                    suggestedName: datedName('我的歌单'),
                  ),
          icon: const Icon(
            CupertinoIcons.folder_badge_plus,
            size: 25,
            color: Colors.white70,
          ),
        ),
      ],
    );
  }

  Widget _buildMobileTransport() {
    return Consumer(
      builder: (context, ref, _) {
        final (isPlaying, isShuffled, repeatMode) = ref.watch(
          playerProvider.select(
            (s) => (s.isPlaying, s.isShuffled, s.repeatMode),
          ),
        );
        final player = ref.read(playerProvider.notifier);
        final (modeIcon, modeLabel) = switch (repeatMode) {
          _ when isShuffled => (CupertinoIcons.shuffle, '随机播放'),
          PlayRepeatMode.one => (CupertinoIcons.repeat_1, '单曲循环'),
          PlayRepeatMode.all => (CupertinoIcons.repeat, '列表循环'),
          PlayRepeatMode.off => (CupertinoIcons.arrow_right_to_line, '不循环'),
        };
        Widget button(
          String tooltip,
          IconData icon,
          double size,
          VoidCallback onPressed, {
          Color color = Colors.white,
        }) =>
            IconButton(
              tooltip: tooltip,
              onPressed: onPressed,
              icon: Icon(icon, size: size, color: color),
            );
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            button(
              modeLabel,
              modeIcon,
              24,
              player.cyclePlayMode,
              color: Colors.white70,
            ),
            button('上一首', CupertinoIcons.backward_end_fill, 29, player.previous),
            button(
              isPlaying ? '暂停' : '播放',
              isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              52,
              player.togglePlayPause,
            ),
            button('下一首', CupertinoIcons.forward_end_fill, 29, player.next),
            button(
              '待播清单',
              Icons.queue_music_rounded,
              29,
              () => ref
                  .read(navigationProvider.notifier)
                  .toggleQueueDrawer(true),
              color: Colors.white70,
            ),
          ],
        );
      },
    );
  }

  /// What is needed less often, small and out of the way.
  Widget _buildMobileTools(BuildContext context, ThemePalette p, SongItem song) {
    Widget tool(
      String tooltip,
      IconData icon,
      VoidCallback? onPressed, {
      bool active = false,
    }) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(
            icon,
            size: 21,
            color: active
                ? p.accentSoft
                : Colors.white.withValues(alpha: onPressed == null ? 0.25 : 0.6),
          ),
        );
    final openAlbum = song.isLocal || !song.album.hasIdentity
        ? null
        : () => ref
            .read(navigationProvider.notifier)
            .openSource(QueueSource.album(song.album));
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Consumer(
          builder: (context, ref, _) {
            final (kind, label) = ref.watch(
              playerProvider.select(
                (s) => (s.selectedAudioDeviceKind, s.selectedAudioDeviceLabel),
              ),
            );
            return tool(
              '播放渠道：${_channelChipLabel(kind, label)}',
              kind == AudioOutputKind.speaker || kind == AudioOutputKind.auto
                  ? CupertinoIcons.device_phone_portrait
                  : _audioOutputIcon(kind),
              () => _showAudioChannelSheet(context),
            );
          },
        ),
        tool(
          _showLyricsMobile ? '返回封面' : '显示歌词',
          CupertinoIcons.quote_bubble,
          _toggleLyrics,
          active: _showLyricsMobile,
        ),
        tool('查看专辑', CupertinoIcons.smallcircle_fill_circle, openAlbum),
        tool(
          '更多操作',
          CupertinoIcons.ellipsis,
          () => showSongContextMenu(
            context: context,
            ref: ref,
            globalPosition: Offset.zero,
            song: song,
            showSleepTimer: true,
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopWideView(
    BuildContext context,
    ThemePalette p,
    SongItem song,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 56),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: LayoutBuilder(
              builder: (context, leftConstraints) {
                final artSize = math
                    .min(330.0, leftConstraints.maxHeight * 0.44)
                    .clamp(160.0, 330.0);
                final compact = leftConstraints.maxHeight < 620;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: _buildAnimatedArtwork(
                            url: song.coverUrl,
                            size: artSize,
                            borderRadius: 14,
                            pausedScale: 0.93,
                          ),
                        ),
                        SizedBox(height: compact ? 18 : 28),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          song.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      if (!song.isLocal) ...[
                                        const SizedBox(width: 8),
                                        PlatformBadge(
                                          platform: song.platform,
                                          compact: true,
                                          solid: true,
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  ArtistLinksText(
                                    artists: song.artists,
                                    fallbackText: song.artistNames,
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: Colors.white.withValues(alpha: 0.75),
                                    ),
                                    linkHoverStyle: const TextStyle(
                                      decoration: TextDecoration.underline,
                                    ),
                                    onArtistTap: song.isLocal
                                        ? null
                                        : (artist) => ref
                                            .read(navigationProvider.notifier)
                                            .openArtistItem(artist),
                                  ),
                                ],
                              ),
                            ),
                            _buildLikeButton(context, p, song),
                          ],
                        ),
                        SizedBox(height: compact ? 12 : 16),
                        _buildProgressSlider(),
                        SizedBox(height: compact ? 12 : 16),
                        _buildTransportRow(),
                        SizedBox(height: compact ? 10 : 14),
                        Center(
                          child: _buildQualityAndChannelPills(context),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 48),
          Expanded(
            flex: 6,
            child: _buildLyricsList(),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsList({double scaleFactor = 1.0}) {
    return RepaintBoundary(
      child: Consumer(
        builder: (context, ref, _) {
          final isPureMusic =
              ref.watch(playerProvider.select((s) => s.isPureMusic));
          final lyrics = ref.watch(playerProvider.select((s) => s.lyrics));
          final lyricFontScale = ref.watch(
            settingsProvider.select((s) => s.lyricFontScale),
          );
          final showTranslation = ref.watch(
            settingsProvider.select((s) => s.showLyricTranslation),
          );
          final fontScale = lyricFontScale * scaleFactor;
          final notifier = ref.read(playerProvider.notifier);

          if (isPureMusic) {
            return const Center(
              child: Text(
                '纯音乐，请欣赏',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
            );
          }

          if (lyrics.isEmpty) {
            return const Center(
              child: Text(
                '暂无歌词',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: Colors.white54,
                ),
              ),
            );
          }

          if (!identical(_lastLyricsIdentity, lyrics) ||
              _lastShowTranslation != showTranslation ||
              (_lastFontScale - fontScale).abs() > 0.001) {
            _lastLyricsIdentity = lyrics;
            _lastShowTranslation = showTranslation;
            _lastFontScale = fontScale;
            _lastActiveIndex = -1;
            _lineKeys.clear();
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final verticalPad =
                  math.max(100.0, (constraints.maxHeight - 64.0) * 0.5);
              return ValueListenableBuilder<int>(
                valueListenable: notifier.activeLyricIndexNotifier,
                // A new line only scrolls the list and restyles two tiles; the
                // list itself is passed through without rebuilding.
                builder: (context, activeIdx, list) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    _scrollToActiveLine(
                      activeIdx,
                      lyrics,
                      showTranslation: showTranslation,
                      fontScale: fontScale,
                    );
                  });
                  return list!;
                },
                child: NotificationListener<ScrollStartNotification>(
                  onNotification: (notification) {
                    if (notification.dragDetails != null) {
                      _lastManualScrollAt = DateTime.now();
                    }
                    return false;
                  },
                  child: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                      ],
                      stops: [0.0, 0.12, 0.88, 1.0],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.symmetric(vertical: verticalPad),
                      itemCount: lyrics.length,
                      addAutomaticKeepAlives: false,
                      itemBuilder: (context, index) => KeyedSubtree(
                        key: _keyForLine(index),
                        child: _LyricLineTile(
                          line: lyrics[index],
                          index: index,
                          activeIndex: notifier.activeLyricIndexNotifier,
                          fontScale: fontScale,
                          showTranslation: showTranslation,
                          onTap: () {
                            _lastManualScrollAt =
                                DateTime.fromMillisecondsSinceEpoch(0);
                            _lastActiveIndex = -1;
                            ref
                                .read(playerProvider.notifier)
                                .seek(lyrics[index].timestamp);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// One lyric line. Listens to the active index itself, so a line change
/// rebuilds only the line that was highlighted and the one that becomes so.
class _LyricLineTile extends StatefulWidget {
  final LyricLine line;
  final int index;
  final ValueListenable<int> activeIndex;
  final double fontScale;
  final bool showTranslation;
  final VoidCallback onTap;

  const _LyricLineTile({
    required this.line,
    required this.index,
    required this.activeIndex,
    required this.fontScale,
    required this.showTranslation,
    required this.onTap,
  });

  @override
  State<_LyricLineTile> createState() => _LyricLineTileState();
}

class _LyricLineTileState extends State<_LyricLineTile> {
  static const Duration _duration = Duration(milliseconds: 240);
  static const double _activeScale = 1.14;

  late bool _isActive = widget.activeIndex.value == widget.index;

  @override
  void initState() {
    super.initState();
    widget.activeIndex.addListener(_onActiveIndexChanged);
  }

  @override
  void didUpdateWidget(covariant _LyricLineTile old) {
    super.didUpdateWidget(old);
    if (old.activeIndex != widget.activeIndex) {
      old.activeIndex.removeListener(_onActiveIndexChanged);
      widget.activeIndex.addListener(_onActiveIndexChanged);
    }
    _isActive = widget.activeIndex.value == widget.index;
  }

  @override
  void dispose() {
    widget.activeIndex.removeListener(_onActiveIndexChanged);
    super.dispose();
  }

  void _onActiveIndexChanged() {
    final active = widget.activeIndex.value == widget.index;
    if (active != _isActive) setState(() => _isActive = active);
  }

  @override
  Widget build(BuildContext context) {
    final translation = widget.line.translation ?? '';
    // The font size stays constant and the highlight is a paint-time scale:
    // animating the size would re-wrap the text and shift every line below on
    // each frame. Text is laid out narrower so the scaled line still fits.
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: AnimatedScale(
            scale: _isActive ? _activeScale : 1.0,
            alignment: Alignment.centerLeft,
            duration: _duration,
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / _activeScale,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: _duration,
                    style: TextStyle(
                      fontSize: 24 * widget.fontScale,
                      fontWeight: FontWeight.w700,
                      height: 1.32,
                      color: _isActive ? Colors.white : const Color(0x57FFFFFF),
                    ),
                    child: Text(widget.line.text),
                  ),
                  if (widget.showTranslation && translation.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    AnimatedDefaultTextStyle(
                      duration: _duration,
                      style: TextStyle(
                        fontSize: 15 * widget.fontScale,
                        fontWeight: FontWeight.w500,
                        height: 1.32,
                        color: _isActive
                            ? const Color(0xD1FFFFFF)
                            : const Color(0x42FFFFFF),
                      ),
                      child: Text(translation),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws nothing, but makes the thin bar easy to hit with a finger.
class _SliderTouchArea extends SliderComponentShape {
  const _SliderTouchArea();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(0, 34);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {}
}

class _ProgressSlider extends ConsumerStatefulWidget {
  /// A thin line with a knob, and the quality between the times.
  final bool slim;

  const _ProgressSlider({this.slim = false});

  @override
  ConsumerState<_ProgressSlider> createState() => _ProgressSliderState();
}

class _ProgressSliderState extends ConsumerState<_ProgressSlider> {
  /// Thumb position while dragging. Seeking only on release keeps the decoder
  /// from restarting (and re-requesting the stream) for every pixel moved.
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final notifier = ref.read(playerProvider.notifier);
    final totalMs = duration.inMilliseconds;
    Duration atFraction(double v) =>
        Duration(milliseconds: (v * totalMs).round());

    return ValueListenableBuilder<Duration>(
      valueListenable: notifier.positionNotifier,
      builder: (context, livePos, _) {
        final playback = Platform.isAndroid || livePos > Duration.zero
            ? livePos
            : ref.read(playerProvider).position;
        final value = _dragValue ??
            (totalMs > 0
                ? (playback.inMilliseconds / totalMs).clamp(0.0, 1.0)
                : 0.0);
        final shown = _dragValue == null ? playback : atFraction(value);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderThemeData(
                trackHeight: widget.slim
                    ? (_dragValue == null ? 2.5 : 5)
                    : (_dragValue == null ? 6 : 10),
                thumbShape: widget.slim
                    ? RoundSliderThumbShape(
                        enabledThumbRadius: _dragValue == null ? 4 : 7,
                        elevation: 0,
                        pressedElevation: 0,
                      )
                    : SliderComponentShape.noThumb,
                overlayShape: const _SliderTouchArea(),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: value,
                onChangeStart: (v) => setState(() => _dragValue = v),
                onChanged: (v) => setState(() => _dragValue = v),
                onChangeEnd: (v) {
                  setState(() => _dragValue = null);
                  notifier.seek(atFraction(v));
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _time(shown),
                if (widget.slim) const _QualityLabel(),
                _time(duration),
              ],
            ),
          ],
        );
      },
    );
  }

  static Widget _time(Duration time) => Text(
        formatDuration(time),
        style: const TextStyle(
          fontSize: 12,
          color: Colors.white60,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
}

class _QualityLabel extends ConsumerWidget {
  const _QualityLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (actual, preferred) = ref.watch(
      playerProvider.select((s) => (s.actualQualityLabel, s.preferredQuality)),
    );
    return Tooltip(
      message: '切换音质',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _LyricsOverlayState._showMobileQualitySheet(
          context,
          ref,
          preferred,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Text(
            actual ?? preferred.label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}

/// The playlist the song came from, between the buttons to close the player
/// and to pass the song on.
class _MobileTopBar extends ConsumerWidget {
  final SongItem? song;

  const _MobileTopBar({required this.song});

  Future<void> _copyLink(BuildContext context, SongItem song) async {
    final link = switch (song.platform) {
      MusicPlatform.netease => 'https://music.163.com/song?id=${song.id}',
      MusicPlatform.qq =>
        'https://y.qq.com/n/ryqq/songDetail/${song.sourceId ?? ''}',
      MusicPlatform.kugou => null,
    };
    await Clipboard.setData(
      ClipboardData(
        text: ['《${song.name}》- ${song.artistNames}', ?link].join('\n'),
      ),
    );
    if (context.mounted) {
      showAppToast(context, link == null ? '已复制歌名和歌手' : '已复制歌曲链接');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = this.song;
    final nav = ref.read(navigationProvider.notifier);
    final source = ref.watch(
      playerProvider.select((s) => s.sources[s.currentSong?.uniqueKey]),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Row(
        children: [
          IconButton(
            tooltip: '收起播放页',
            onPressed: () => nav.toggleLyricsOverlay(false),
            icon: const Icon(
              CupertinoIcons.chevron_down,
              color: Colors.white70,
              size: 23,
            ),
          ),
          Expanded(
            child: source == null
                ? const SizedBox.shrink()
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => nav.openSource(source),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        source.title,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
          ),
          IconButton(
            tooltip: '复制歌曲链接',
            onPressed: song == null || song.isLocal
                ? null
                : () => _copyLink(context, song),
            icon: const Icon(
              CupertinoIcons.arrowshape_turn_up_right,
              color: Colors.white70,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}
