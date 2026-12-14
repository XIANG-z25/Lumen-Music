import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/netease_client.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/artist_links.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';

class ArtistDetailPage extends ConsumerStatefulWidget {
  final MediaTarget target;

  const ArtistDetailPage({super.key, required this.target});

  @override
  ConsumerState<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends ConsumerState<ArtistDetailPage> {
  bool _showAllHotSongs = false;

  @override
  void didUpdateWidget(covariant ArtistDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _showAllHotSongs = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final asyncDetail = ref.watch(artistDetailProvider(widget.target));
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final authState = ref.watch(authProvider);
    final navState = ref.watch(navigationProvider);
    final localMusic = ref.watch(localMusicProvider);
    final isCompact = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final bottomPad = isCompact ? 136.0 : 48.0;

    return asyncDetail.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.person_crop_circle_badge_exclam,
                size: 40, color: p.textTertiary),
            const SizedBox(height: 10),
            Text(
              '加载艺人详情失败: $err',
              style: TextStyle(color: p.textSecondary),
            ),
          ],
        ),
      ),
      data: (detail) {
        final artist = detail.artist;
        final hotSongs = detail.hotSongs;
        final visibleSongs = _showAllHotSongs || hotSongs.length <= 10
            ? hotSongs
            : hotSongs.take(10).toList();
        final hasBio =
            artist.briefDesc.isNotEmpty || detail.introductions.isNotEmpty;
        final metaParts = <String>[
          if (artist.musicSize > 0) '${artist.musicSize} 首歌曲',
          if (artist.albumSize > 0) '${artist.albumSize} 张专辑',
        ];
        final metaLine = metaParts.join(' • ');

        return CustomScrollView(
          key: RouteStorageScope.scrollKey(context, 'artist'),
          slivers: [
            if (navState.canGoBack)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(isCompact ? 8 : 28, 12, hPad, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          ref.read(navigationProvider.notifier).goBack(),
                      icon: Icon(
                        CupertinoIcons.chevron_back,
                        size: 16,
                        color: p.accent,
                      ),
                      label: Text(
                        '返回',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  navState.canGoBack ? 8 : 24,
                  hPad,
                  20,
                ),
                child: isCompact
                    ? _buildCompactHeader(
                        context,
                        p,
                        detail,
                        artist,
                        metaLine,
                        hasBio,
                        hotSongs,
                      )
                    : _buildDesktopHeader(
                        context,
                        p,
                        detail,
                        artist,
                        metaLine,
                        hasBio,
                        hotSongs,
                      ),
              ),
            ),
            if (hotSongs.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 10),
                  child: Row(
                    children: [
                      Text(
                        '热门歌曲',
                        style: TextStyle(
                          fontSize: isCompact ? 19 : 21,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      if (hotSongs.length > 10)
                        TextButton(
                          onPressed: () => setState(
                            () => _showAllHotSongs = !_showAllHotSongs,
                          ),
                          child: Text(
                            _showAllHotSongs
                                ? '收起'
                                : '查看全部 (${hotSongs.length})',
                            style: TextStyle(
                              fontSize: 13,
                              color: p.accent,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                sliver: SliverList.builder(
                  itemCount: visibleSongs.length,
                  itemBuilder: (context, index) {
                    final song = visibleSongs[index];
                    return SongRow(
                      index: index,
                      song: song,
                      isPlaying: currentSongKey == song.uniqueKey,
                      isLiked: authState.isSongLiked(song),
                      badgeText: localMusic.isDownloaded(
                        song.id,
                        uniqueKey: song.uniqueKey,
                      )
                          ? '已下载'
                          : null,
                      onTap: () => ref
                          .read(playerProvider.notifier)
                          .playQueue(hotSongs, initialIndex: index),
                      onToggleLike: authState.isPlatformLoggedIn(song.platform)
                          ? () async {
                              final res = await ref
                                  .read(authProvider.notifier)
                                  .toggleLikeSong(song);
                              if (context.mounted) {
                                showAppToast(context, res.message);
                              }
                            }
                          : null,
                      onSecondaryTapUp: (details) => showSongContextMenu(
                        context: context,
                        ref: ref,
                        globalPosition: details.globalPosition,
                        song: song,
                      ),
                      onMorePressed: (pos) => showSongContextMenu(
                        context: context,
                        ref: ref,
                        globalPosition: pos,
                        song: song,
                      ),
                    );
                  },
                ),
              ),
            ],
            if (detail.albums.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 26, hPad, bottomPad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '热门专辑',
                        style: TextStyle(
                          fontSize: isCompact ? 19 : 21,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cardWidth = responsiveGridCardWidth(
                            constraints.maxWidth,
                            desktopWidth: 176,
                          );
                          return Wrap(
                            spacing: isCompact ? 10 : 20,
                            runSpacing: isCompact ? 14 : 24,
                            children: [
                              for (final album in detail.albums)
                                AlbumCard(
                                  album: album,
                                  width: cardWidth,
                                  onTap: () => ref
                                      .read(navigationProvider.notifier)
                                      .openAlbumItem(album),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
          ],
        );
      },
    );
  }

  Widget _buildArtistAvatar(ThemePalette p, ArtistItem artist, double size) {
    final url = (artist.picUrl ?? '').trim();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.surfaceElevated,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipOval(
        child: url.startsWith('http://') || url.startsWith('https://')
            ? Builder(
                builder: (context) {
                  final resolved = NeteaseNetworkImage.resolveArtworkUrl(
                    url,
                    targetPx: 320,
                  );
                  return Image(
                    image: NeteaseNetworkImage(
                      resolved.primary,
                      fallbackUrl: resolved.fallback,
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      CupertinoIcons.person_fill,
                      size: size * 0.44,
                      color: p.textTertiary,
                    ),
                  );
                },
              )
            : Icon(
                CupertinoIcons.person_fill,
                size: size * 0.44,
                color: p.textTertiary,
              ),
      ),
    );
  }

  void _openBioSheet(BuildContext context, ArtistDetailResult detail) {
    final artist = detail.artist;
    unawaitedShowBioSheet(
      context,
      title: artist.name,
      subtitle: artist.alias.isNotEmpty ? artist.alias.join(' / ') : '歌手简介',
      description: artist.briefDesc,
      sections: detail.introductions,
    );
  }

  void unawaitedShowBioSheet(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String description,
    required List<ArtistIntroSection> sections,
  }) {
    showCollectionIntroSheet(
      context,
      title: title,
      subtitle: subtitle,
      description: description,
      sections: sections,
    );
  }

  Widget _buildCompactHeader(
    BuildContext context,
    ThemePalette p,
    ArtistDetailResult detail,
    ArtistItem artist,
    String metaLine,
    bool hasBio,
    List<SongItem> hotSongs,
  ) {
    return Column(
      children: [
        _buildArtistAvatar(p, artist, 136),
        const SizedBox(height: 14),
        PlatformLabelChip(platform: artist.platform, compact: true),
        const SizedBox(height: 8),
        Text(
          artist.name,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: p.textPrimary,
          ),
        ),
        if (artist.alias.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            artist.alias.join(' / '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: p.textSecondary),
          ),
        ],
        if (metaLine.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            metaLine,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: p.accent,
            ),
          ),
        ],
        if (hasBio) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => _openBioSheet(context, detail),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '歌手简介',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '查看详情 ›',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.accent,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  if (artist.briefDesc.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      artist.briefDesc,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: hotSongs.isEmpty
                    ? null
                    : () => ref
                        .read(playerProvider.notifier)
                        .playQueue(hotSongs, initialIndex: 0),
                icon: const Icon(CupertinoIcons.play_fill, size: 15),
                label: const Text('播放热门'),
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: hotSongs.isEmpty
                    ? null
                    : () {
                        final shuffled = List.of(hotSongs)..shuffle();
                        ref
                            .read(playerProvider.notifier)
                            .playQueue(shuffled, initialIndex: 0);
                      },
                icon: const Icon(CupertinoIcons.shuffle, size: 15),
                label: const Text('随机播放'),
                style: FilledButton.styleFrom(
                  backgroundColor: p.surfaceElevated,
                  foregroundColor: p.accent,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesktopHeader(
    BuildContext context,
    ThemePalette p,
    ArtistDetailResult detail,
    ArtistItem artist,
    String metaLine,
    bool hasBio,
    List<SongItem> hotSongs,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildArtistAvatar(p, artist, 176),
        const SizedBox(width: 28),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlatformLabelChip(platform: artist.platform),
              const SizedBox(height: 8),
              Text(
                artist.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: p.textPrimary,
                ),
              ),
              if (artist.alias.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  artist.alias.join(' / '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                ),
              ],
              if (metaLine.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  metaLine,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.accent,
                  ),
                ),
              ],
              if (hasBio) ...[
                const SizedBox(height: 10),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => _openBioSheet(context, detail),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (artist.briefDesc.isNotEmpty)
                          Text(
                            artist.briefDesc,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: p.textSecondary,
                              height: 1.45,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          '查看完整歌手简介 ›',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: hotSongs.isEmpty
                        ? null
                        : () => ref
                            .read(playerProvider.notifier)
                            .playQueue(hotSongs, initialIndex: 0),
                    icon: const Icon(CupertinoIcons.play_fill, size: 15),
                    label: const Text('播放热门'),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: hotSongs.isEmpty
                        ? null
                        : () {
                            final shuffled = List.of(hotSongs)..shuffle();
                            ref
                                .read(playerProvider.notifier)
                                .playQueue(shuffled, initialIndex: 0);
                          },
                    icon: const Icon(CupertinoIcons.shuffle, size: 15),
                    label: const Text('随机播放'),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.surfaceElevated,
                      foregroundColor: p.accent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
