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
import '../../providers/recent_play_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';

final _cloudRecentSongsProvider = FutureProvider<List<SongItem>>((ref) async {
  final auth = ref.watch(authProvider);
  if (!auth.isPlatformLoggedIn(MusicPlatform.netease)) return const [];
  return NeteaseClient.instance.getRecentSongs(limit: 100);
});

class RecentPlayedPage extends ConsumerWidget {
  const RecentPlayedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final localSongs = ref.watch(recentPlayedSongsProvider);
    final cloudAsync = ref.watch(_cloudRecentSongsProvider);
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final auth = ref.watch(authProvider);
    final localMusic = ref.watch(localMusicProvider);
    final settings = ref.watch(settingsProvider);
    final activePlatform = ref.watch(effectivePlatformProvider);

    final cloudSongs = cloudAsync.asData?.value ?? const <SongItem>[];
    final seen = <String>{};
    final songs = <SongItem>[];
    void addIfVisible(SongItem s) {
      if (!settings.aggregationMode &&
          !s.isLocal &&
          s.platform != activePlatform) {
        return;
      }
      if (seen.add(s.uniqueKey)) {
        songs.add(s);
      }
    }

    for (final s in localSongs) {
      addIfVisible(s);
    }
    for (final s in cloudSongs) {
      addIfVisible(s);
    }

    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'recent'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              hPad,
              canGoBack ? 10 : (isMobile ? 16 : 24),
              hPad,
              16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (canGoBack)
                  Align(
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
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '最近播放',
                              style: TextStyle(
                                fontSize: isMobile ? 28 : 32,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            GestureDetector(
                              onTap: () => showPlatformAccountMenu(context),
                              child: settings.aggregationMode
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.accentSoft,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: p.accent.withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Text(
                                        '全平台',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: p.accent,
                                        ),
                                      ),
                                    )
                                  : PlatformLabelChip(
                                      platform: activePlatform,
                                      compact: true,
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${songs.length} 首最近听过的歌曲',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (cloudAsync.isLoading)
                          const Padding(
                            padding: EdgeInsets.only(right: 12),
                            child: CupertinoActivityIndicator(radius: 9),
                          ),
                        if (auth.isPlatformLoggedIn(MusicPlatform.netease) &&
                            (settings.aggregationMode ||
                                activePlatform == MusicPlatform.netease))
                          IconButton(
                            tooltip: '同步云端最近播放',
                            onPressed: () =>
                                ref.invalidate(_cloudRecentSongsProvider),
                            icon: Icon(
                              CupertinoIcons.refresh,
                              size: 17,
                              color: p.textSecondary,
                            ),
                          ),
                        if (localSongs.isNotEmpty)
                          TextButton(
                            onPressed: () async {
                              await ref
                                  .read(recentPlayProvider.notifier)
                                  .clearHistory();
                              if (context.mounted) {
                                showAppToast(context, '已清空本地播放记录');
                              }
                            },
                            child: Text(
                              '清空本地记录',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: songs.isEmpty
                          ? null
                          : () => ref
                              .read(playerProvider.notifier)
                              .playQueue(songs, initialIndex: 0),
                      icon: const Icon(CupertinoIcons.play_fill, size: 15),
                      label: const Text('播放全部'),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: songs.isEmpty
                          ? null
                          : () {
                              final shuffled = List.of(songs)..shuffle();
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
                          horizontal: 18,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(color: p.divider, height: 1),
              ],
            ),
          ),
        ),
        if (songs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Center(
                child: Text(
                  '暂无最近播放记录，播放任意歌曲后会自动记录在这里',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 14),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              hPad,
              0,
              hPad,
              isMobile ? 136 : 48,
            ),
            sliver: SliverList.builder(
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                final isDownloaded = localMusic.isDownloaded(
                  song.id,
                  uniqueKey: song.uniqueKey,
                );
                return SongRow(
                  index: index,
                  song: song,
                  isPlaying: currentSongKey == song.uniqueKey,
                  isLiked: auth.isSongLiked(song),
                  badgeText: song.isLocal
                      ? '本地'
                      : (isDownloaded ? '已下载' : null),
                  onTap: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(songs, initialIndex: index),
                  onToggleLike: !song.isLocal &&
                          auth.isPlatformLoggedIn(song.platform)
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
    );
  }
}
