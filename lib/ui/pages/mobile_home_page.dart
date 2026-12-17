import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/recommend/music_taste.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/queue_source.dart';
import '../../providers/recent_play_provider.dart';
import '../../providers/recommend_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/cover_tint.dart';
import '../widgets/media_shelf.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/save_actions.dart';
import '../widgets/taste_sheet.dart';
import 'login_dialog.dart';
import 'mobile_library_home_page.dart';

/// First tab on phones. Every shelf loads on its own when it gets near the
/// screen, so a slow source does not hold back the others.
class MobileHomePage extends ConsumerWidget {
  const MobileHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final tastes = ref.watch(tastesProvider);
    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surfaceCard,
      onRefresh: () async {
        refreshRecommendations(ref);
        try {
          await ref.read(tasteMixProvider.future);
        } catch (_) {
          // The shelves show their own retry buttons.
        }
      },
      child: ListView(
        key: RouteStorageScope.scrollKey(context, 'home'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: kMobileBarsExtent),
        children: [
          const _HomeHeader(),
          const SizedBox(height: 6),
          const ShelfHeader(title: '为你精选'),
          const SizedBox(height: 4),
          const _PicksShelf(),
          const _RecentShelf(),
          const _DailyShelf(),
          const _NewReleasesShelf(),
          const _PlaylistsShelf(),
          for (final taste in tastes) _TastePlaylistsShelf(taste: taste),
          const _TasteFooter(),
        ],
      ),
    );
  }
}

class _HomeHeader extends ConsumerWidget {
  const _HomeHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final platform = ref.watch(effectivePlatformProvider);
    final needsLogin = aggregationMode
        ? !auth.isLoggedIn
        : !auth.isPlatformLoggedIn(platform);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: responsiveHorizontalPadding(context),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showPlatformAccountMenu(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        aggregationMode ? '全平台聚合' : platform.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        CupertinoIcons.chevron_down,
                        size: 11,
                        color: p.textSecondary,
                      ),
                    ],
                  ),
                ),
                Text(
                  '主页',
                  style: TextStyle(
                    fontSize: 33,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.25,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          _PillButton(
            icon: CupertinoIcons.slider_horizontal_3,
            label: '口味',
            onTap: () => showTasteSheet(context),
          ),
          if (needsLogin) ...[
            const SizedBox(width: 8),
            _PillButton(
              label: '登录',
              onTap: () => showDialog<bool>(
                context: context,
                builder: (_) => LoginDialog(initialPlatform: platform),
              ),
            ),
          ],
          const SizedBox(width: 12),
          MobileAccountAvatarButton(auth: auth),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;

  const _PillButton({this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.textPrimary.withValues(alpha: p.isDark ? 0.10 : 0.06),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: p.accent),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Large cards
// ---------------------------------------------------------------------------

class _PicksShelf extends ConsumerWidget {
  const _PicksShelf();

  static const double _footerHeight = 84;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tastes = ref.watch(tastesProvider);
    final hasDaily = ref.watch(
      listenNowProvider.select(
        (data) => data.value?.dailySongs.isNotEmpty ?? false,
      ),
    );
    final keys = <SongMixKey>[
      (mix: SongMix.taste, taste: null),
      if (hasDaily) (mix: SongMix.daily, taste: null),
      for (final taste in tastes) (mix: SongMix.newReleases, taste: taste),
    ];
    final width =
        math.min(MediaQuery.sizeOf(context).width * 0.62, 280).toDouble();
    final footer = _footerHeight * shelfTextScale(context);
    return CardShelf(
      storageId: 'picks',
      itemCount: keys.length,
      cardWidth: width,
      height: width + footer,
      itemBuilder: (context, index) => _PickCard(
        key: ValueKey(keys[index]),
        mixKey: keys[index],
        width: width,
        footerHeight: footer,
      ),
    );
  }
}

class _PickCard extends ConsumerWidget {
  final SongMixKey mixKey;
  final double width;
  final double footerHeight;

  const _PickCard({
    super.key,
    required this.mixKey,
    required this.width,
    required this.footerHeight,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final value = ref.watch(songMixProvider(mixKey));
    final songs = value.value ?? const <SongItem>[];
    final taste = mixKey.taste;
    final base = taste?.color ??
        (mixKey.mix == SongMix.daily ? const Color(0xFF3F4FA8) : p.accent);
    final (eyebrow, detail) = switch (mixKey.mix) {
      SongMix.taste => (
          '每次刷新都不一样',
          ref.watch(tastesProvider).map((t) => t.label).join(' · '),
        ),
      SongMix.daily => ('根据你的听歌记录', _artistSummary(songs)),
      SongMix.newReleases => (
          taste!.isLanguage ? '最新发行' : '热门歌曲',
          _artistSummary(songs),
        ),
    };
    const white = Colors.white;
    final cover = songs.firstOrNull?.coverUrl ?? '';
    final tint = mixKey.mix == SongMix.taste || cover.isEmpty
        ? null
        : ref.watch(coverTintProvider(cover)).value;
    final ground = (tint ?? CoverTint.of(base)).deep;

    return GestureDetector(
      onLongPress: songs.isEmpty
          ? null
          : () => showSaveSongsSheet(
                context,
                ref,
                songs: songs,
                suggestedName: datedName(songMixTitle(mixKey)),
              ),
      onTap: () => ref
          .read(navigationProvider.notifier)
          .openMix(mixKey.mix, taste: taste),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: ground,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: width,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  // The cover melts into the text below.
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        ground,
                        ground.withValues(alpha: 0.55),
                        ground.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.14, 0.42],
                    ),
                  ),
                  child: songs.isEmpty
                    ? ColoredBox(
                        color: base,
                        child: Center(
                          child: value.isLoading
                              ? const CupertinoActivityIndicator(color: white)
                              : const Icon(
                                  CupertinoIcons.music_note_2,
                                  size: 56,
                                  color: Colors.white38,
                                ),
                        ),
                      )
                    : mixKey.mix == SongMix.taste
                        ? _Collage(songs: songs, size: width)
                        : AlbumArt(
                            url: songs.first.coverUrl,
                            size: width,
                            borderRadius: 0,
                          ),
                ),
              ),
              SizedBox(
                height: footerHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              eyebrow,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                            Text(
                              songMixTitle(mixKey),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 18,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                                color: white,
                              ),
                            ),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '播放${songMixTitle(mixKey)}',
                        onPressed: songs.isEmpty
                            ? null
                            : () => ref
                                .read(playerProvider.notifier)
                                .playQueue(
                                  songs,
                                  source: QueueSource(
                                    AppSection.mix,
                                    mix: mixKey,
                                  ),
                                ),
                        icon: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0x40FFFFFF),
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox.square(
                            dimension: 38,
                            child: Icon(
                              CupertinoIcons.play_fill,
                              size: 17,
                              color: white,
                            ),
                          ),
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
    );
  }

  static String _artistSummary(List<SongItem> songs) {
    final names = <String>{
      for (final song in songs.take(8))
        if (song.artists.isNotEmpty) song.artists.first.name,
    };
    return names.take(3).join('、');
  }
}

/// The first four covers in a square.
class _Collage extends StatelessWidget {
  final List<SongItem> songs;
  final double size;

  const _Collage({required this.songs, required this.size});

  @override
  Widget build(BuildContext context) {
    if (songs.length < 4) {
      return AlbumArt(url: songs.first.coverUrl, size: size, borderRadius: 0);
    }
    Widget cover(int i) => AlbumArt(
          url: songs[i].coverUrl,
          size: size / 2,
          borderRadius: 0,
        );
    return Column(
      children: [
        Row(children: [cover(0), cover(1)]),
        Row(children: [cover(2), cover(3)]),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shelves
// ---------------------------------------------------------------------------

class _RecentShelf extends ConsumerWidget {
  const _RecentShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(recentPlayedSongsProvider);
    if (songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShelfHeader(
            title: '最近播放',
            onTap: () => ref
                .read(navigationProvider.notifier)
                .pushSection(AppSection.recentPlayed),
          ),
          const SizedBox(height: 4),
          CardShelf(
            storageId: 'recent',
            itemCount: math.min(songs.length, 12),
            cardWidth: shelfCardWidth(context),
            height: cardShelfHeight(context, textLines: 2),
            itemBuilder: (context, index) => MediaCoverCard(
              title: songs[index].name,
              titleLines: 1,
              subtitle: songs[index].artistNames,
              coverUrl: songs[index].coverUrl,
              width: shelfCardWidth(context),
              platform: songs[index].isLocal ? null : songs[index].platform,
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .playQueue(
                    songs,
                    initialIndex: index,
                    source: const QueueSource(AppSection.recentPlayed),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyShelf extends ConsumerWidget {
  const _DailyShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(
      listenNowProvider.select((data) => data.value?.dailySongs),
    );
    if (songs == null || songs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        children: [
          ShelfHeader(
            title: '每日推荐',
            onTap: () =>
                ref.read(navigationProvider.notifier).openMix(SongMix.daily),
            trailing: ShelfAction(
              label: '全部收藏',
              onTap: () => showSaveSongsSheet(
                context,
                ref,
                songs: songs,
                suggestedName: datedName('每日推荐'),
              ),
            ),
          ),
          SongPager(
            storageId: 'daily',
            songs: songs,
            onPlay: (i) => ref
                .read(playerProvider.notifier)
                .playQueue(
                  songs,
                  initialIndex: i,
                  source: QueueSource.mix(SongMix.daily),
                ),
          ),
        ],
      ),
    );
  }
}

/// New songs with a language filter right on the shelf.
class _NewReleasesShelf extends ConsumerStatefulWidget {
  const _NewReleasesShelf();

  @override
  ConsumerState<_NewReleasesShelf> createState() => _NewReleasesShelfState();
}

class _NewReleasesShelfState extends ConsumerState<_NewReleasesShelf>
    with AutomaticKeepAliveClientMixin {
  MusicTaste? _taste;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final value = ref.watch(newReleasesProvider(_taste));
    final options = <MusicTaste?>[
      null,
      ...MusicTaste.values.where((t) => t.isLanguage),
    ];
    return AsyncShelf<SongItem>(
      value: value,
      height: SongPager.height(context),
      onRetry: () => ref.invalidate(tasteSongsProvider),
      header: Column(
        children: [
          ShelfHeader(
            title: '新歌速递',
            onTap: () => ref
                .read(navigationProvider.notifier)
                .openMix(SongMix.newReleases, taste: _taste),
          ),
          SizedBox(
            height: 36,
            child: ListView.separated(
              key: const PageStorageKey('new-languages'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(
                horizontal: responsiveHorizontalPadding(context),
              ),
              itemCount: options.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => TasteChip(
                label: options[index]?.label ?? '混合',
                selected: options[index] == _taste,
                onTap: () => setState(() => _taste = options[index]),
              ),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
      builder: (songs) => SongPager(
        storageId: 'new',
        songs: songs,
        onPlay: (i) => ref.read(playerProvider.notifier).playQueue(
              songs,
              initialIndex: i,
              source: QueueSource.mix(SongMix.newReleases, taste: _taste),
            ),
      ),
    );
  }
}

class _PlaylistsShelf extends ConsumerWidget {
  const _PlaylistsShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncShelf<PlaylistItem>(
      value: ref.watch(homePlaylistsProvider),
      height: cardShelfHeight(context),
      onRetry: () => refreshRecommendations(ref),
      header: const ShelfHeader(title: '适合你的歌单'),
      builder: (playlists) => _PlaylistRow(storageId: 'for-you', playlists: playlists),
    );
  }
}

class _TastePlaylistsShelf extends ConsumerWidget {
  final MusicTaste taste;

  const _TastePlaylistsShelf({required this.taste});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncShelf<PlaylistItem>(
      value: ref.watch(tastePlaylistsProvider(taste)),
      height: cardShelfHeight(context),
      onRetry: () => ref.invalidate(tastePlaylistsProvider(taste)),
      header: ShelfHeader(
        title: taste.label,
        onTap: () => ref.read(navigationProvider.notifier).openTaste(taste),
      ),
      builder: (playlists) => _PlaylistRow(
        storageId: taste.id,
        playlists: playlists.take(12).toList(),
      ),
    );
  }
}

class _PlaylistRow extends ConsumerWidget {
  final String storageId;
  final List<PlaylistItem> playlists;

  const _PlaylistRow({required this.storageId, required this.playlists});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = shelfCardWidth(context);
    return CardShelf(
      storageId: storageId,
      itemCount: playlists.length,
      cardWidth: width,
      height: cardShelfHeight(context),
      itemBuilder: (context, index) => PlaylistCard(
        playlist: playlists[index],
        width: width,
        onTap: () => ref
            .read(navigationProvider.notifier)
            .openPlaylistItem(playlists[index]),
      ),
    );
  }
}

class _TasteFooter extends StatelessWidget {
  const _TasteFooter();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        children: [
          Text(
            '想听点别的？',
            style: TextStyle(fontSize: 13.5, color: p.textSecondary),
          ),
          TextButton(
            onPressed: () => showTasteSheet(context),
            child: Text(
              '调整推荐口味',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
