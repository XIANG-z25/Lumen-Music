import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';

class PlaylistDetailPage extends ConsumerWidget {
  final MediaTarget target;

  const PlaylistDetailPage({super.key, required this.target});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final asyncDetail = ref.watch(playlistDetailProvider(target));
    final authState = ref.watch(authProvider);
    final favoriteTarget =
        authState.favoritePlaylistFor(target.platform)?.toTarget();
    PlaylistItem? removablePlaylist;
    for (final item in authState.createdPlaylistsFor(target.platform)) {
      if (item.toTarget() == target && item.toTarget() != favoriteTarget) {
        removablePlaylist = item;
        break;
      }
    }

    return asyncDetail.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Text(
          '加载歌单失败: $err',
          style: TextStyle(color: p.textSecondary),
        ),
      ),
      data: (detail) {
        final pl = detail.playlist;
        final tracks = detail.tracks;
        return _TrackCollectionDetailView(
          platform: pl.platform,
          title: pl.name,
          coverUrl: pl.coverImgUrl.isNotEmpty
              ? pl.coverImgUrl
              : (tracks.isNotEmpty ? tracks.first.coverUrl : ''),
          metaLine: [
            if (pl.creatorName.isNotEmpty) pl.creatorName,
            '${tracks.length} 首歌曲',
          ].join(' • '),
          description: pl.description,
          descriptionLabel: '歌单简介',
          tracks: tracks,
          removablePlaylist: removablePlaylist,
        );
      },
    );
  }
}

class AlbumDetailPage extends ConsumerWidget {
  final MediaTarget target;

  const AlbumDetailPage({super.key, required this.target});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final asyncDetail = ref.watch(albumDetailProvider(target));

    return asyncDetail.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Text(
          '加载专辑失败: $err',
          style: TextStyle(color: p.textSecondary),
        ),
      ),
      data: (detail) {
        final album = detail.album;
        final tracks = detail.tracks;
        return _TrackCollectionDetailView(
          platform: album.platform,
          title: album.name,
          coverUrl: album.picUrl.isNotEmpty
              ? album.picUrl
              : (tracks.isNotEmpty ? tracks.first.coverUrl : ''),
          metaLine: [
            if (album.publishYear.isNotEmpty) '${album.publishYear} 年',
            '${tracks.length} 首歌曲',
            if (album.company.isNotEmpty) album.company,
          ].join(' • '),
          artists: album.artists,
          fallbackArtistText: album.artistName,
          description: album.description,
          descriptionLabel: '专辑简介',
          tracks: tracks,
        );
      },
    );
  }
}

class _TrackCollectionDetailView extends ConsumerWidget {
  final MusicPlatform platform;
  final String title;
  final String coverUrl;
  final String metaLine;
  final List<ArtistItem> artists;
  final String fallbackArtistText;
  final String description;
  final String descriptionLabel;
  final List<SongItem> tracks;
  final PlaylistItem? removablePlaylist;

  const _TrackCollectionDetailView({
    required this.platform,
    required this.title,
    required this.coverUrl,
    required this.metaLine,
    this.artists = const [],
    this.fallbackArtistText = '',
    required this.description,
    this.descriptionLabel = '简介',
    required this.tracks,
    this.removablePlaylist,
  });

  Widget _buildMetaHeader(
    BuildContext context,
    WidgetRef ref,
    ThemePalette p, {
    required TextAlign textAlign,
    required double fontSize,
  }) {
    final hasArtists = artists.isNotEmpty || fallbackArtistText.isNotEmpty;
    if (!hasArtists) {
      return Text(
        metaLine,
        textAlign: textAlign,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          color: p.accent,
        ),
      );
    }

    return Column(
      crossAxisAlignment: textAlign == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        ArtistLinksText(
          artists: artists,
          fallbackText: fallbackArtistText,
          textAlign: textAlign,
          style: TextStyle(
            fontSize: fontSize + 1,
            fontWeight: FontWeight.w600,
            color: p.accent,
          ),
          onArtistTap: (artist) => ref
              .read(navigationProvider.notifier)
              .openArtistItem(artist),
        ),
        if (metaLine.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            metaLine,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: fontSize - 0.5,
              color: p.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildIntroPreview(BuildContext context, ThemePalette p, bool isCompact) {
    final subtitle = [
      if (artists.isNotEmpty) artists.map((a) => a.name).join(' / ')
      else if (fallbackArtistText.isNotEmpty) fallbackArtistText,
      if (metaLine.isNotEmpty) metaLine,
    ].join(' • ');

    void openFull() => showCollectionIntroSheet(
          context,
          title: title,
          subtitle: subtitle,
          description: description,
        );

    if (isCompact) {
      return GestureDetector(
        onTap: openFull,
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
                    descriptionLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '查看全文 ›',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.accent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: openFull,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              description,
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
              '查看完整$descriptionLabel ›',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final authState = ref.watch(authProvider);
    final navState = ref.watch(navigationProvider);
    final localMusic = ref.watch(localMusicProvider);
    final isCompact = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final bottomPad = isCompact ? 136.0 : 48.0;

    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'collection'),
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
                ? Column(
                    children: [
                      AlbumArt(
                        url: coverUrl,
                        size: 200,
                        borderRadius: 14,
                        withShadow: true,
                      ),
                      const SizedBox(height: 16),
                      PlatformLabelChip(platform: platform, compact: true),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildMetaHeader(
                        context,
                        ref,
                        p,
                        textAlign: TextAlign.center,
                        fontSize: 13.5,
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _buildIntroPreview(context, p, true),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => ref
                                      .read(playerProvider.notifier)
                                      .playQueue(tracks, initialIndex: 0),
                              icon: const Icon(
                                CupertinoIcons.play_fill,
                                size: 15,
                              ),
                              label: const Text('播放'),
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () {
                                      final shuffled = List.of(tracks)
                                        ..shuffle();
                                      ref
                                          .read(playerProvider.notifier)
                                          .playQueue(
                                            shuffled,
                                            initialIndex: 0,
                                          );
                                    },
                              icon: const Icon(
                                CupertinoIcons.shuffle,
                                size: 15,
                              ),
                              label: const Text('随机播放'),
                              style: FilledButton.styleFrom(
                                backgroundColor: p.surfaceElevated,
                                foregroundColor: p.accent,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AlbumArt(
                        url: coverUrl,
                        size: 210,
                        borderRadius: 12,
                        withShadow: true,
                      ),
                      const SizedBox(width: 28),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PlatformLabelChip(platform: platform),
                            const SizedBox(height: 8),
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _buildMetaHeader(
                              context,
                              ref,
                              p,
                              textAlign: TextAlign.start,
                              fontSize: 14,
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              _buildIntroPreview(context, p, false),
                            ],
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                FilledButton.icon(
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => ref
                                          .read(playerProvider.notifier)
                                          .playQueue(tracks, initialIndex: 0),
                                  icon: const Icon(
                                    CupertinoIcons.play_fill,
                                    size: 15,
                                  ),
                                  label: const Text('播放'),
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
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () {
                                          final shuffled = List.of(tracks)
                                            ..shuffle();
                                          ref
                                              .read(playerProvider.notifier)
                                              .playQueue(
                                                shuffled,
                                                initialIndex: 0,
                                              );
                                        },
                                  icon: const Icon(
                                    CupertinoIcons.shuffle,
                                    size: 15,
                                  ),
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
                  ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Column(
              children: [
                if (!isCompact)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 32,
                          child: Text(
                            '#',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 58),
                        Expanded(
                          flex: 5,
                          child: Text(
                            '歌曲',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 4,
                          child: Text(
                            '专辑',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textTertiary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 60),
                        SizedBox(
                          width: 48,
                          child: Text(
                            '时长',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textTertiary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Divider(color: p.divider, height: 1),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
          sliver: SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final song = tracks[index];
              final isCurrent = currentSongKey == song.uniqueKey;
              final isLiked = authState.isSongLiked(song);
              return SongRow(
                index: index,
                song: song,
                isPlaying: isCurrent,
                isLiked: isLiked,
                badgeText: localMusic.isDownloaded(
                  song.id,
                  uniqueKey: song.uniqueKey,
                )
                    ? '已下载'
                    : null,
                onTap: () => ref
                    .read(playerProvider.notifier)
                    .playQueue(tracks, initialIndex: index),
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
                  removablePlaylist: removablePlaylist,
                ),
                onMorePressed: (pos) => showSongContextMenu(
                  context: context,
                  ref: ref,
                  globalPosition: pos,
                  song: song,
                  removablePlaylist: removablePlaylist,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
