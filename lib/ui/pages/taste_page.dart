import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/recommend/music_taste.dart';
import '../../models/music_models.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/recommend_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/media_shelf.dart';
import '../widgets/page_back_button.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';

/// Songs and playlists of one language or style.
class TastePage extends ConsumerWidget {
  final MusicTaste taste;

  const TastePage({super.key, required this.taste});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final playlists = ref.watch(tastePlaylistsProvider(taste));
    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'taste'),
      slivers: [
        SliverList.list(
          children: [
            const PageBackButton(),
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 0),
              child: Text(
                taste.label,
                style: TextStyle(
                  fontSize: 33,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: p.textPrimary,
                ),
              ),
            ),
            AsyncShelf<SongItem>(
              value: ref.watch(newReleasesProvider(taste)),
              height: SongPager.height(context),
              onRetry: () => ref.invalidate(tasteSongsProvider(taste)),
              header: ShelfHeader(
                title: taste.isLanguage ? '新歌' : '热门歌曲',
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .openMix(SongMix.newReleases, taste: taste),
              ),
              builder: (songs) => SongPager(
                storageId: 'songs',
                songs: songs,
                onPlay: (i) => ref
                    .read(playerProvider.notifier)
                    .playQueue(songs, initialIndex: i),
              ),
            ),
            AsyncShelf<PlaylistItem>(
              value: playlists,
              height: 200,
              onRetry: () => ref.invalidate(tastePlaylistsProvider(taste)),
              header: const ShelfHeader(title: '歌单'),
              builder: (_) => const SizedBox(height: 4),
            ),
          ],
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, isMobile ? kMobileBarsExtent : 48),
          sliver: SliverCardGrid(
            itemCount: playlists.value?.length ?? 0,
            desktopCardWidth: 176,
            itemBuilder: (context, index, cardWidth) {
              final playlist = playlists.value![index];
              return PlaylistCard(
                playlist: playlist,
                width: cardWidth,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .openPlaylistItem(playlist),
              );
            },
          ),
        ),
      ],
    );
  }
}
