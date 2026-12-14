import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/artist_links.dart';
import '../widgets/platform_badge.dart';
import '../widgets/song_context_menu.dart';
import 'login_dialog.dart';

class LyricsOverlay extends ConsumerStatefulWidget {
  const LyricsOverlay({super.key});

  @override
  ConsumerState<LyricsOverlay> createState() => _LyricsOverlayState();
}

class _LyricsOverlayState extends ConsumerState<LyricsOverlay> {
  final ScrollController _scrollController = ScrollController();
  int _lastActiveIndex = -1;
  bool _showLyricsMobile = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToActiveLine(int activeIndex) {
    if (activeIndex < 0 || activeIndex == _lastActiveIndex) return;
    _lastActiveIndex = activeIndex;
    if (!_scrollController.hasClients) return;

    const estimatedItemHeight = 76.0;
    final targetOffset =
        (activeIndex * estimatedItemHeight - 160).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final player = ref.watch(playerProvider);
    final auth = ref.watch(authProvider);
    final settings = ref.watch(settingsProvider);
    final song = player.currentSong;

    final activeIdx = player.activeLyricIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToActiveLine(activeIdx);
    });

    return Material(
      color: AppleMusicColors.windowBg,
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
          ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 80, sigmaY: 80),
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
          ),
          SafeArea(
            child: Column(
              children: [
                // Top close bar
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    MediaQuery.sizeOf(context).width < 720 ? 10 : 16,
                    24,
                    MediaQuery.sizeOf(context).width < 720 ? 4 : 8,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (MediaQuery.sizeOf(context).width < 720)
                        Container(
                          width: 38,
                          height: 4.5,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.36),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      Row(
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
                                player,
                                auth,
                                settings,
                                song,
                                activeIdx,
                                constraints,
                              );
                            }
                            return _buildDesktopWideView(
                              context,
                              p,
                              player,
                              auth,
                              settings,
                              song,
                              activeIdx,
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
    AuthState auth,
    SongItem song,
  ) {
    final isPlatformLoggedIn = auth.isPlatformLoggedIn(song.platform);
    final isLiked = auth.isSongLiked(song);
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
          color: isLiked ? p.accent : Colors.white70,
        ),
      ),
    );
  }

  Widget _buildProgressSlider(PlayerState player) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
            thumbColor: Colors.white,
          ),
          child: Slider(
            value: player.duration.inMilliseconds > 0
                ? (player.position.inMilliseconds /
                        player.duration.inMilliseconds)
                    .clamp(0.0, 1.0)
                : 0.0,
            onChanged: (v) {
              final target = Duration(
                milliseconds:
                    (v * player.duration.inMilliseconds).round(),
              );
              ref.read(playerProvider.notifier).seek(target);
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatDuration(player.position),
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
            Text(
              formatDuration(player.duration),
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTransportRow(
    ThemePalette p,
    PlayerState player, {
    bool showModes = false,
  }) {
    final repeatIcon = switch (player.repeatMode) {
      PlayRepeatMode.off => CupertinoIcons.repeat,
      PlayRepeatMode.all => CupertinoIcons.repeat,
      PlayRepeatMode.one => CupertinoIcons.repeat_1,
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (showModes)
          IconButton(
            onPressed: () =>
                ref.read(playerProvider.notifier).toggleShuffle(),
            icon: Icon(
              CupertinoIcons.shuffle,
              size: 20,
              color: player.isShuffled ? p.accent : Colors.white60,
            ),
          ),
        IconButton(
          onPressed: () => ref.read(playerProvider.notifier).previous(),
          icon: const Icon(
            CupertinoIcons.backward_fill,
            size: 30,
            color: Colors.white,
          ),
        ),
        IconButton(
          onPressed: () => ref.read(playerProvider.notifier).togglePlayPause(),
          icon: Icon(
            player.isPlaying
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_fill,
            size: 42,
            color: Colors.white,
          ),
        ),
        IconButton(
          onPressed: () => ref.read(playerProvider.notifier).next(),
          icon: const Icon(
            CupertinoIcons.forward_fill,
            size: 30,
            color: Colors.white,
          ),
        ),
        if (showModes)
          IconButton(
            onPressed: () =>
                ref.read(playerProvider.notifier).cycleRepeatMode(),
            icon: Icon(
              repeatIcon,
              size: 20,
              color: player.repeatMode != PlayRepeatMode.off
                  ? p.accent
                  : Colors.white60,
            ),
          ),
      ],
    );
  }

  Future<void> _showMobileQualitySheet(
    BuildContext context,
    PlayerState player,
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
                      trailing: player.preferredQuality == q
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

  Widget _buildMobilePortraitView(
    BuildContext context,
    ThemePalette p,
    PlayerState player,
    AuthState auth,
    SettingsState settings,
    SongItem song,
    int activeIdx,
    BoxConstraints constraints,
  ) {
    final isCompactWindow = constraints.maxHeight < 540;
    final artSize = math
        .min(
          constraints.maxWidth - (isCompactWindow ? 88 : 64),
          constraints.maxHeight * (isCompactWindow ? 0.34 : 0.42),
        )
        .clamp(88.0, 320.0);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompactWindow ? 18 : 24,
        0,
        isCompactWindow ? 18 : 24,
        isCompactWindow ? 8 : 16,
      ),
      child: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.96, end: 1.0)
                        .animate(animation),
                    child: child,
                  ),
                );
              },
              child: !_showLyricsMobile
                  ? Column(
                      key: const ValueKey('mobile-cover-view'),
                      children: [
                        const Spacer(),
                        AnimatedScale(
                          scale: player.isPlaying ? 1.0 : 0.92,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                          child: AlbumArt(
                            url: song.coverUrl,
                            size: artSize,
                            borderRadius: isCompactWindow ? 12 : 16,
                            withShadow: true,
                          ),
                        ),
                        const Spacer(),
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
                                          style: TextStyle(
                                            fontSize: isCompactWindow ? 17 : 21,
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
                                  const SizedBox(height: 3),
                                  ArtistLinksText(
                                    artists: song.artists,
                                    fallbackText: song.artistNames,
                                    style: TextStyle(
                                      fontSize: isCompactWindow ? 13 : 15,
                                      color: Colors.white.withValues(alpha: 0.78),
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
                            _buildLikeButton(context, p, auth, song),
                            Builder(
                              builder: (btnCtx) => IconButton(
                                onPressed: () {
                                  final box =
                                      btnCtx.findRenderObject() as RenderBox?;
                                  final pos = box != null
                                      ? box.localToGlobal(
                                          Offset(
                                            box.size.width / 2,
                                            box.size.height,
                                          ),
                                        )
                                      : Offset.zero;
                                  showSongContextMenu(
                                    context: context,
                                    ref: ref,
                                    globalPosition: pos,
                                    song: song,
                                  );
                                },
                                icon: const Icon(
                                  CupertinoIcons.ellipsis_circle,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: isCompactWindow ? 6 : 14),
                        _buildProgressSlider(player),
                        SizedBox(height: isCompactWindow ? 2 : 10),
                        _buildTransportRow(p, player, showModes: true),
                        SizedBox(height: isCompactWindow ? 2 : 10),
                      ],
                    )
                  : Column(
                      key: const ValueKey('mobile-lyrics-view'),
                      children: [
                        Row(
                          children: [
                            AlbumArt(
                              url: song.coverUrl,
                              size: isCompactWindow ? 38 : 46,
                              borderRadius: 8,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    song.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  ArtistLinksText(
                                    artists: song.artists,
                                    fallbackText: song.artistNames,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Colors.white70,
                                    ),
                                    onArtistTap: song.isLocal
                                        ? null
                                        : (artist) => ref
                                            .read(navigationProvider.notifier)
                                            .openArtist(
                                              artist.id,
                                              title: artist.name,
                                            ),
                                  ),
                                ],
                              ),
                            ),
                            _buildLikeButton(context, p, auth, song),
                          ],
                        ),
                        SizedBox(height: isCompactWindow ? 6 : 12),
                        Expanded(
                          child: _buildLyricsList(
                            player,
                            activeIdx,
                            settings.lyricFontScale * 0.88,
                            settings.showLyricTranslation,
                          ),
                        ),
                        SizedBox(height: isCompactWindow ? 4 : 8),
                        _buildProgressSlider(player),
                        const SizedBox(height: 4),
                        _buildTransportRow(p, player),
                      ],
                    ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: _showLyricsMobile ? '返回封面' : '显示歌词',
                onPressed: () =>
                    setState(() => _showLyricsMobile = !_showLyricsMobile),
                icon: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _showLyricsMobile
                        ? Colors.white.withValues(alpha: 0.25)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    CupertinoIcons.quote_bubble_fill,
                    size: 20,
                    color: _showLyricsMobile ? Colors.white : Colors.white60,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _showMobileQualitySheet(context, player),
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
                    player.actualQualityLabel ?? player.preferredQuality.label,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '待播清单',
                onPressed: () {
                  ref
                      .read(navigationProvider.notifier)
                      .toggleQueueDrawer(true);
                },
                icon: const Icon(
                  CupertinoIcons.list_bullet,
                  size: 20,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopWideView(
    BuildContext context,
    ThemePalette p,
    PlayerState player,
    AuthState auth,
    SettingsState settings,
    SongItem song,
    int activeIdx,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 56),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: AnimatedScale(
                        scale: player.isPlaying ? 1.0 : 0.93,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        child: AlbumArt(
                          url: song.coverUrl,
                          size: 330,
                          borderRadius: 14,
                          withShadow: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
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
                        _buildLikeButton(context, p, auth, song),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildProgressSlider(player),
                    const SizedBox(height: 16),
                    _buildTransportRow(p, player),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
          Expanded(
            flex: 6,
            child: _buildLyricsList(
              player,
              activeIdx,
              settings.lyricFontScale,
              settings.showLyricTranslation,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsList(
    PlayerState player,
    int activeIdx,
    double fontScale,
    bool showTranslation,
  ) {
    if (player.isPureMusic) {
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

    if (player.lyrics.isEmpty) {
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

    return ShaderMask(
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
        padding: const EdgeInsets.symmetric(vertical: 140),
        itemCount: player.lyrics.length,
        itemBuilder: (context, index) {
          final line = player.lyrics[index];
          final isActive = index == activeIdx;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () =>
                  ref.read(playerProvider.notifier).seek(line.timestamp),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 240),
                  style: TextStyle(
                    fontSize: (isActive ? 28 : 23) * fontScale,
                    fontWeight: FontWeight.w700,
                    height: 1.32,
                    color: isActive
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.34),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line.text),
                      if (showTranslation &&
                          line.translation != null &&
                          line.translation!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          line.translation!,
                          style: TextStyle(
                            fontSize: (isActive ? 17 : 15) * fontScale,
                            fontWeight: FontWeight.w500,
                            color: isActive
                                ? Colors.white.withValues(alpha: 0.82)
                                : Colors.white.withValues(alpha: 0.26),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
