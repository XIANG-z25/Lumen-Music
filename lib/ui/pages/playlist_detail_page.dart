import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverFixedExtentList;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/recommend_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/action_buttons.dart';
import '../widgets/album_art.dart';
import '../widgets/artist_links.dart';
import '../widgets/page_back_button.dart';
import '../widgets/page_backdrop.dart';
import '../widgets/platform_badge.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/save_actions.dart';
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
            if (!isMobileUi(context)) '${tracks.length} 首歌曲',
          ].join(' • '),
          description: pl.description,
          descriptionLabel: '歌单简介',
          tracks: tracks,
          removablePlaylist: removablePlaylist,
          // The answer lacks what the app knows from the link, like whether
          // this is a chart.
          savablePlaylist: authState.isOwnPlaylist(target)
              ? null
              : PlaylistItem(
                  id: target.id,
                  name: pl.name,
                  coverImgUrl: pl.coverImgUrl,
                  description: pl.description,
                  trackCount: tracks.length,
                  playCount: pl.playCount,
                  creatorName: pl.creatorName,
                  creatorUserId: pl.creatorUserId,
                  platform: target.platform,
                  sourceId: target.sourceId,
                  dirId: target.dirId,
                  listId: target.listId,
                  isChart: target.isChart,
                ),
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
            if (!isMobileUi(context)) '${tracks.length} 首歌曲',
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

/// Songs chosen by the app, such as the taste mix or the daily picks.
class SongMixPage extends ConsumerWidget {
  final SongMixKey mixKey;

  const SongMixPage({super.key, required this.mixKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(songMixProvider(mixKey));
    final tracks = value.value;
    if (tracks == null) {
      return Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: responsiveHorizontalPadding(context),
            ),
            child: const PageBackButton(),
          ),
          Expanded(
            child: Center(
              child: value.hasError
                  ? TextButton(
                      onPressed: () => refreshRecommendations(ref),
                      child: const Text('没有加载出来，点按重试'),
                    )
                  : const CupertinoActivityIndicator(radius: 14),
            ),
          ),
        ],
      );
    }
    final source = switch (mixKey) {
      (mix: SongMix.taste, taste: _) =>
        ref.watch(tastesProvider).map((t) => t.label).join(' · '),
      (mix: SongMix.daily, taste: _) => '根据你的听歌记录，每天更新',
      (mix: SongMix.newReleases, taste: final taste) =>
        taste == null || taste.isLanguage ? '最新发行' : '热门歌曲',
    };
    return _TrackCollectionDetailView(
      title: songMixTitle(mixKey),
      coverUrl: tracks.firstOrNull?.coverUrl ?? '',
      metaLine: isMobileUi(context)
          ? source
          : '$source • ${tracks.length} 首歌曲',
      description: '',
      tracks: tracks,
      saveName: datedName(songMixTitle(mixKey)),
      onRefresh: mixKey.mix == SongMix.daily
          ? null
          : () => ref.read(recommendSeedProvider.notifier).refresh(),
    );
  }
}

class _TrackCollectionDetailView extends ConsumerWidget {
  final MusicPlatform? platform;
  final String title;
  final String coverUrl;
  final String metaLine;
  final List<ArtistItem> artists;
  final String fallbackArtistText;
  final String description;
  final String descriptionLabel;
  final List<SongItem> tracks;
  final PlaylistItem? removablePlaylist;

  /// Somebody else's playlist, which can be added to the library as it is.
  final PlaylistItem? savablePlaylist;

  /// Name for a playlist made of these songs, the [title] by default.
  final String? saveName;

  /// Replaces the songs with other ones. Offered as a button when set.
  final VoidCallback? onRefresh;

  const _TrackCollectionDetailView({
    this.platform,
    required this.title,
    required this.coverUrl,
    required this.metaLine,
    this.artists = const [],
    this.fallbackArtistText = '',
    required this.description,
    this.descriptionLabel = '简介',
    required this.tracks,
    this.removablePlaylist,
    this.savablePlaylist,
    this.saveName,
    this.onRefresh,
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
          color: p.textSecondary,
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

  void _play(WidgetRef ref, {required bool shuffled}) => ref
      .read(playerProvider.notifier)
      .playQueue(shuffled ? (tracks.toList()..shuffle()) : tracks);

  Widget _buildActions(BuildContext context, WidgetRef ref) {
    final playlist = savablePlaylist;
    final actions = [
      if (playlist != null)
        _SavePlaylistPill(playlist: playlist, songs: tracks),
      if (tracks.isNotEmpty)
        ActionPill(
          icon: CupertinoIcons.text_badge_plus,
          label: '全部收藏',
          onTap: () => showSaveSongsSheet(
            context,
            ref,
            songs: tracks,
            suggestedName: saveName ?? title,
          ),
        ),
      if (onRefresh != null)
        ActionPill(
          icon: CupertinoIcons.refresh,
          label: '换一批',
          onTap: onRefresh!,
        ),
    ];
    if (!isMobileUi(context)) {
      return Wrap(spacing: 10, runSpacing: 10, children: actions);
    }
    if (actions.length == 1) {
      return Center(child: SizedBox(width: 190, child: actions.single));
    }
    return Row(
      children: [
        for (final (i, action) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: action),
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
      final style = TextStyle(fontSize: 12.5, color: p.textSecondary);
      return Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: openFull,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    description.replaceAll(RegExp(r'\s+'), ' ').trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 11,
                  color: p.textTertiary,
                ),
              ],
            ),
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
    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final downloadedKeys = ref.watch(downloadedSongKeysProvider);
    final isCompact = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final bottomPad = isCompact ? kMobileBarsExtent : 48.0;

    final currentIndex = currentSongKey == null
        ? -1
        : tracks.indexWhere((song) => song.uniqueKey == currentSongKey);
    // Set while the list is built, which is before anyone can tap the button.
    late BuildContext listContext;

    final page = CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'collection'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: const PageBackButton(),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              hPad,
              canGoBack ? 8 : 24,
              hPad,
              isCompact ? 14 : 20,
            ),
            child: isCompact
                ? Column(
                    children: [
                      AlbumArt(
                        url: coverUrl,
                        size: (MediaQuery.sizeOf(context).width * 0.64)
                            .clamp(160.0, 300.0),
                        borderRadius: 18,
                        withShadow: true,
                      ),
                      const SizedBox(height: 18),
                      if (platform != null &&
                          PlatformBadgeScope.shows(context, platform!)) ...[
                        PlatformLabelChip(platform: platform!, compact: true),
                        const SizedBox(height: 8),
                      ],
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
                      const SizedBox(height: 16),
                      _buildActions(context, ref),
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
                            if (platform != null) ...[
                              PlatformLabelChip(platform: platform!),
                              const SizedBox(height: 8),
                            ],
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
                                      : () => _play(ref, shuffled: false),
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
                                      : () => _play(ref, shuffled: true),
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
                            const SizedBox(height: 14),
                            _buildActions(context, ref),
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
                if (isCompact)
                  _PlayAllRow(
                    songs: tracks,
                    onPlay: () => _play(ref, shuffled: false),
                    onShuffle: () => _play(ref, shuffled: true),
                  )
                else
                  Divider(color: p.divider, height: 1),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
          sliver: SongSliverList(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              listContext = context;
              final song = tracks[index];
              final isCurrent = currentSongKey == song.uniqueKey;
              final isLiked = authState.isSongLiked(song);
              return SongRow(
                index: index,
                song: song,
                isPlaying: isCurrent,
                isLiked: isLiked,
                badgeText: downloadedKeys.contains(song.uniqueKey)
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
    return BackdropCover(
      url: coverUrl,
      child: !isCompact || currentIndex < 0
          ? page
          : Stack(
              children: [
                page,
                Positioned(
                  right: 18,
                  bottom: kMobileBarsExtent - 30,
                  child: _LocateButton(
                    onTap: () => _scrollToSong(listContext, currentIndex),
                  ),
                ),
              ],
            ),
    );
  }

  /// [row] is any built row of the list.
  void _scrollToSong(BuildContext row, int index) {
    if (!row.mounted) return;
    final list = row.findAncestorRenderObjectOfType<RenderSliverFixedExtentList>();
    if (list == null) return;
    final position = Scrollable.of(row).position;
    final top = list.constraints.precedingScrollExtent +
        index * songRowExtent(row) -
        position.viewportDimension * 0.3;
    position.animateTo(
      top.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }
}

/// Finds the current song in a long list.
class _LocateButton extends StatelessWidget {
  final VoidCallback onTap;

  const _LocateButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: '定位到正在播放',
      child: Material(
        color: p.barBg,
        shape: CircleBorder(side: BorderSide(color: p.barEdge)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 42,
            child: Icon(
              Icons.my_location_rounded,
              size: 19,
              color: p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayAllRow extends StatelessWidget {
  final List<SongItem> songs;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  const _PlayAllRow({
    required this.songs,
    required this.onPlay,
    required this.onShuffle,
  });

  String get _summary {
    final total = songs.fold(Duration.zero, (sum, song) => sum + song.duration);
    final hours = total.inHours;
    final minutes = total.inMinutes % 60;
    return [
      '${songs.length}首',
      if (total.inMinutes > 0)
        hours > 0 ? '$hours小时$minutes分钟' : '$minutes分钟',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = songs.isNotEmpty;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? onPlay : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: p.accentGradient,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(
                          dimension: 46,
                          child: Padding(
                            // The triangle only looks centred off-centre.
                            padding: EdgeInsets.only(left: 2),
                            child: Icon(
                              CupertinoIcons.play_fill,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '播放全部',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _summary,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '随机播放',
            onPressed: enabled ? onShuffle : null,
            icon: Icon(CupertinoIcons.shuffle, size: 21, color: p.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// Adds the playlist to the library, like the same button in the official apps.
class _SavePlaylistPill extends ConsumerStatefulWidget {
  final PlaylistItem playlist;
  final List<SongItem> songs;

  const _SavePlaylistPill({required this.playlist, required this.songs});

  @override
  ConsumerState<_SavePlaylistPill> createState() => _SavePlaylistPillState();
}

class _SavePlaylistPillState extends ConsumerState<_SavePlaylistPill> {
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    await togglePlaylistSaved(
      context,
      ref,
      widget.playlist,
      loadSongs: () async => widget.songs,
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(
      authProvider.select((a) => a.isPlaylistSaved(widget.playlist.toTarget())),
    );
    return ActionPill(
      icon: saved ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
      label: saved ? '已收藏' : '收藏歌单',
      active: saved,
      busy: _busy,
      onTap: _toggle,
    );
  }
}
