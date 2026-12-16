import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import 'login_dialog.dart';
import 'mobile_library_home_page.dart';

class ListenNowPage extends ConsumerWidget {
  const ListenNowPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final asyncData = ref.watch(listenNowProvider);
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final needsLogin = aggregationMode
        ? !auth.isLoggedIn
        : !auth.isPlatformLoggedIn(activePlatform);

    return asyncData.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.wifi_slash,
              size: 40,
              color: p.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              '加载失败: $err',
              style: TextStyle(color: p.textSecondary),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => ref.invalidate(listenNowProvider),
              style: FilledButton.styleFrom(backgroundColor: p.accent),
              child: const Text('重试', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
      data: (data) {
        final isMobile = isMobileUi(context);
        final hPad = responsiveHorizontalPadding(context);
        final sectionPad = EdgeInsets.symmetric(horizontal: isMobile ? hPad : 0);
        final shelfPad = EdgeInsets.symmetric(horizontal: isMobile ? hPad : 0);
        final textScale =
            MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4);
        final singleColumn =
            MediaQuery.sizeOf(context).width - hPad * 2 <= 500;
        Widget newSongTile(int i) => _CompactSongTile(
              song: data.newSongs[i],
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .playQueue(data.newSongs, initialIndex: i),
              onSecondaryTapUp: (details) => showSongContextMenu(
                context: context,
                ref: ref,
                globalPosition: details.globalPosition,
                song: data.newSongs[i],
              ),
            );
        return ListView(
          key: RouteStorageScope.scrollKey(context, 'listen_now'),
          padding: EdgeInsets.fromLTRB(
            isMobile ? 0 : hPad,
            isMobile ? 16 : 24,
            isMobile ? 0 : hPad,
            isMobile ? 136 : 48,
          ),
          children: [
            Padding(
              padding: sectionPad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '现在就听',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.6,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => showPlatformAccountMenu(context),
                        child: aggregationMode
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: p.accentSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: p.accent.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  '全平台聚合',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.accent,
                                  ),
                                ),
                              )
                            : PlatformLabelChip(
                                platform: activePlatform,
                                compact: isMobile,
                              ),
                      ),
                      const Spacer(),
                      if (needsLogin && !isMobile)
                        OutlinedButton.icon(
                          onPressed: () => showDialog<bool>(
                            context: context,
                            builder: (_) =>
                                LoginDialog(initialPlatform: activePlatform),
                          ),
                          icon: Icon(
                            CupertinoIcons.person_crop_circle,
                            size: 16,
                            color: p.accent,
                          ),
                          label: Text(
                            aggregationMode
                                ? '登录账号同步歌单'
                                : '登录${activePlatform.label}账号',
                            style: TextStyle(
                              fontSize: 13,
                              color: p.textPrimary,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: p.divider),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        )
                      else if (isMobile)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (needsLogin) ...[
                              TextButton(
                                onPressed: () => showDialog<bool>(
                                  context: context,
                                  builder: (_) => LoginDialog(
                                    initialPlatform: activePlatform,
                                  ),
                                ),
                                child: Text(
                                  '登录',
                                  style: TextStyle(
                                    color: p.accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            MobileAccountAvatarButton(auth: auth),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Divider(color: p.divider, height: 1),
                ],
              ),
            ),
            if (data.dailySongs.isNotEmpty) ...[
              SizedBox(height: isMobile ? 20 : 24),
              _HorizontalShelf(
                title: '每日推荐',
                desktopCardWidth: 164,
                desktopHeight: 224,
                mobileHeightBuilder: (cardWidth) =>
                    cardWidth + 8 + 44 * textScale,
                desktopSpacing: 16,
                mobileSpacing: 10,
                headerPadding: sectionPad,
                listPadding: shelfPad,
                mobileLeftInset: hPad,
                headerExtra: TextButton(
                  onPressed: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(data.dailySongs, initialIndex: 0),
                  child: Text(
                    '播放全部',
                    style: TextStyle(
                      color: p.accent,
                      fontSize: 13,
                    ),
                  ),
                ),
                itemCount: data.dailySongs.take(12).length,
                itemBuilder: (context, index, cardWidth) {
                  final song = data.dailySongs[index];
                  return _QuickSongCard(
                    song: song,
                    width: cardWidth,
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .playQueue(data.dailySongs, initialIndex: index),
                    onSecondaryTapUp: (details) => showSongContextMenu(
                      context: context,
                      ref: ref,
                      globalPosition: details.globalPosition,
                      song: song,
                    ),
                  );
                },
              ),
            ],
            SizedBox(height: isMobile ? 22 : 28),
            _HorizontalShelf(
              title: '精选推荐歌单',
              desktopCardWidth: 172,
              desktopHeight: 236,
              mobileHeightBuilder: (cardWidth) =>
                  cardWidth + 10 + 58 * textScale,
              desktopSpacing: 18,
              mobileSpacing: 10,
              headerPadding: sectionPad,
              listPadding: shelfPad,
              mobileLeftInset: hPad,
              itemCount: data.personalizedPlaylists.length,
              itemBuilder: (context, index, cardWidth) {
                final pl = data.personalizedPlaylists[index];
                return PlaylistCard(
                  playlist: pl,
                  width: cardWidth,
                  onTap: () => ref
                      .read(navigationProvider.notifier)
                      .openPlaylistItem(pl),
                );
              },
            ),
            if (data.newSongs.isNotEmpty && singleColumn) ...[
              const SizedBox(height: 22),
              Padding(
                padding: sectionPad,
                child: const _SectionHeader(title: '最新单曲'),
              ),
              const SizedBox(height: 14),
              // Separate children so the list inflates them one at a time
              // instead of the whole section in a single frame.
              for (var i = 0; i < data.newSongs.length; i++)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    isMobile ? hPad : 0,
                    0,
                    isMobile ? hPad : 0,
                    10,
                  ),
                  child: newSongTile(i),
                ),
            ] else if (data.newSongs.isNotEmpty) ...[
              SizedBox(height: isMobile ? 22 : 28),
              Padding(
                padding: sectionPad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _SectionHeader(title: '最新单曲'),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth > 760
                            ? 3
                            : (constraints.maxWidth > 500 ? 2 : 1);
                        const spacing = 14.0;
                        final itemWidth =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                                columns;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: 10,
                          children: [
                            for (var i = 0; i < data.newSongs.length; i++)
                              SizedBox(width: itemWidth, child: newSongTile(i)),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _HorizontalShelf extends StatefulWidget {
  final String title;
  final double desktopCardWidth;
  final double desktopHeight;
  final double Function(double cardWidth) mobileHeightBuilder;
  final double desktopSpacing;
  final double mobileSpacing;
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry listPadding;
  final double mobileLeftInset;
  final Widget? headerExtra;
  final int itemCount;
  final Widget Function(BuildContext context, int index, double cardWidth)
      itemBuilder;

  const _HorizontalShelf({
    required this.title,
    required this.desktopCardWidth,
    required this.desktopHeight,
    required this.mobileHeightBuilder,
    this.desktopSpacing = 16,
    this.mobileSpacing = 10,
    this.headerPadding = EdgeInsets.zero,
    this.listPadding = EdgeInsets.zero,
    this.mobileLeftInset = 16,
    this.headerExtra,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<_HorizontalShelf> createState() => _HorizontalShelfState();
}

class _HorizontalShelfState extends State<_HorizontalShelf> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isMobile = isMobileUi(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: widget.headerPadding,
          child: Row(
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              if (widget.headerExtra != null) widget.headerExtra!,
              if (!isMobile) ...[
                IconButton(
                  tooltip: '向左翻页',
                  onPressed: () => _scrollBy(-420),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    CupertinoIcons.chevron_left,
                    size: 16,
                    color: p.textSecondary,
                  ),
                ),
                IconButton(
                  tooltip: '向右翻页',
                  onPressed: () => _scrollBy(420),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final spacing =
                isMobile ? widget.mobileSpacing : widget.desktopSpacing;
            final cardWidth = responsiveHorizontalCardWidth(
              constraints.maxWidth,
              isMobile: isMobile,
              desktopWidth: widget.desktopCardWidth,
              leftInset: widget.mobileLeftInset,
              mobileSpacing: widget.mobileSpacing,
            );
            final shelfHeight = isMobile
                ? widget.mobileHeightBuilder(cardWidth)
                : widget.desktopHeight;

            return SizedBox(
              height: shelfHeight,
              child: ListView.separated(
                controller: _controller,
                padding: isMobile ? widget.listPadding : EdgeInsets.zero,
                scrollDirection: Axis.horizontal,
                itemCount: widget.itemCount,
                separatorBuilder: (_, _) => SizedBox(width: spacing),
                itemBuilder: (context, index) =>
                    widget.itemBuilder(context, index, cardWidth),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Text(
      title,
      style: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: p.textPrimary,
      ),
    );
  }
}

class _QuickSongCard extends StatelessWidget {
  final SongItem song;
  final double width;
  final VoidCallback onTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  const _QuickSongCard({
    required this.song,
    this.width = 164,
    required this.onTap,
    this.onSecondaryTapUp,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isCompact = width < 130;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        onSecondaryTapUp: onSecondaryTapUp,
        onLongPressStart: onSecondaryTapUp == null
            ? null
            : (details) => onSecondaryTapUp!(
                  TapUpDetails(
                    kind: PointerDeviceKind.touch,
                    globalPosition: details.globalPosition,
                  ),
                ),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  AlbumArt(
                    url: song.coverUrl,
                    size: width,
                    borderRadius: isCompact ? 8 : 10,
                    withShadow: true,
                  ),
                  if (!song.isLocal)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: PlatformBadge(
                        platform: song.platform,
                        compact: true,
                        solid: true,
                      ),
                    ),
                ],
              ),
              SizedBox(height: isCompact ? 6 : 8),
              Text(
                song.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isCompact ? 12 : 13,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                song.album.name.isNotEmpty
                    ? '${song.artistNames} · ${song.album.name}'
                    : song.artistNames,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isCompact ? 11 : 12,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactSongTile extends StatefulWidget {
  final SongItem song;
  final VoidCallback onTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  const _CompactSongTile({
    required this.song,
    required this.onTap,
    this.onSecondaryTapUp,
  });

  @override
  State<_CompactSongTile> createState() => _CompactSongTileState();
}

class _CompactSongTileState extends State<_CompactSongTile> {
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
        onSecondaryTapUp: widget.onSecondaryTapUp,
        onLongPressStart: widget.onSecondaryTapUp == null
            ? null
            : (details) => widget.onSecondaryTapUp!(
                  TapUpDetails(
                    kind: PointerDeviceKind.touch,
                    globalPosition: details.globalPosition,
                  ),
                ),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _hovered
                ? p.surfaceElevated
                : p.surfaceCard.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              AlbumArt(url: widget.song.coverUrl, size: 48, borderRadius: 6),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        if (!widget.song.isLocal) ...[
                          const SizedBox(width: 6),
                          PlatformBadge(
                            platform: widget.song.platform,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.song.album.name.isNotEmpty
                          ? '${widget.song.artistNames} · ${widget.song.album.name}'
                          : widget.song.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovered)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    CupertinoIcons.play_fill,
                    size: 15,
                    color: p.accent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
