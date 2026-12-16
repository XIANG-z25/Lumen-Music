import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/playlist_card.dart';
import 'created_playlists_page.dart';

class _RefreshActionButton extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final String doneToast;

  const _RefreshActionButton({
    required this.onRefresh,
    required this.doneToast,
  });

  @override
  State<_RefreshActionButton> createState() => _RefreshActionButtonState();
}

class _RefreshActionButtonState extends State<_RefreshActionButton> {
  bool _refreshing = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FilledButton.icon(
      onPressed: _refreshing
          ? null
          : () async {
              setState(() => _refreshing = true);
              await widget.onRefresh();
              if (!context.mounted) return;
              setState(() => _refreshing = false);
              showAppToast(context, widget.doneToast);
            },
      icon: Icon(
        _refreshing ? CupertinoIcons.hourglass : CupertinoIcons.refresh,
        size: 15,
      ),
      label: Text(_refreshing ? '刷新中...' : '刷新'),
      style: FilledButton.styleFrom(
        backgroundColor: p.surfaceElevated,
        foregroundColor: p.textPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}

class SubscribedPlaylistsPage extends ConsumerWidget {
  const SubscribedPlaylistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final sectionPlatform =
        ref.watch(navigationProvider.select((n) => n.sectionPlatform));

    if (aggregationMode && sectionPlatform == null) {
      final loggedInPlatforms = auth.loggedInPlatforms;
      final totalCount = loggedInPlatforms.fold<int>(
        0,
        (sum, pl) => sum + auth.subscribedPlaylistsFor(pl).length,
      );
      return CollectionGridPage(
        title: '我收藏的歌单',
        subtitle: auth.isLoggedIn
            ? '$totalCount 个收藏歌单（已按平台分组）'
            : '登录后按平台查看你收藏的歌单',
        loggedOutHint: '请先登录至少一个音乐平台账号',
        emptyHint: '暂无收藏歌单',
        isLoggedIn: auth.isLoggedIn,
        loginPlatform: activePlatform,
        trailingAction: _RefreshActionButton(
          onRefresh: () => ref.read(authProvider.notifier).refreshPlaylists(),
          doneToast: '已刷新收藏歌单',
        ),
        customSliver: PlatformGroupedCollectionBody(
          loggedInPlatforms: loggedInPlatforms,
          emptyHint: '暂无收藏歌单',
          sections: {
            for (final platform in loggedInPlatforms)
              platform: (cardWidth) => [
                    for (final item in auth.subscribedPlaylistsFor(platform))
                      PlaylistCard(
                        playlist: item,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openPlaylistItem(item),
                      ),
                  ],
          },
        ),
        cardBuilder: (_) => const [],
      );
    }

    final targetPlatform =
        aggregationMode && sectionPlatform != null
            ? sectionPlatform
            : activePlatform;
    final isLoggedIn = auth.isPlatformLoggedIn(targetPlatform);
    final playlists = auth.subscribedPlaylistsFor(targetPlatform);

    return CollectionGridPage(
      title: '我收藏的歌单',
      subtitle: isLoggedIn
          ? '${targetPlatform.label} · ${playlists.length} 个收藏歌单'
          : '登录后查看你收藏的${targetPlatform.label}歌单',
      loggedOutHint: '请先登录${targetPlatform.label}账号查看你收藏的歌单',
      emptyHint: '暂无收藏歌单',
      isLoggedIn: isLoggedIn,
      loginPlatform: targetPlatform,
      trailingAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (aggregationMode && auth.loggedInPlatforms.length > 1) ...[
            OutlinedButton(
              onPressed: () => ref
                  .read(navigationProvider.notifier)
                  .setSectionPlatform(null),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: p.divider),
                foregroundColor: p.textPrimary,
              ),
              child: const Text('查看全部平台'),
            ),
            const SizedBox(width: 8),
          ],
          _RefreshActionButton(
            onRefresh: () =>
                ref.read(authProvider.notifier).refreshPlaylists(targetPlatform),
            doneToast: '已刷新收藏歌单',
          ),
        ],
      ),
      cardBuilder: (cardWidth) => [
        for (final item in playlists)
          PlaylistCard(
            playlist: item,
            width: cardWidth,
            onTap: () => ref
                .read(navigationProvider.notifier)
                .openPlaylistItem(item),
          ),
      ],
    );
  }
}

class SubscribedAlbumsPage extends ConsumerWidget {
  const SubscribedAlbumsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final sectionPlatform =
        ref.watch(navigationProvider.select((n) => n.sectionPlatform));

    if (aggregationMode && sectionPlatform == null) {
      final loggedInPlatforms = auth.loggedInPlatforms;
      final totalCount = loggedInPlatforms.fold<int>(
        0,
        (sum, pl) => sum + auth.subscribedAlbumsFor(pl).length,
      );
      return CollectionGridPage(
        title: '我收藏的专辑',
        subtitle: auth.isLoggedIn
            ? '$totalCount 张收藏专辑（已按平台分组）'
            : '登录后按平台查看你收藏的专辑',
        loggedOutHint: '请先登录至少一个音乐平台账号',
        emptyHint: '暂无收藏专辑',
        isLoggedIn: auth.isLoggedIn,
        loginPlatform: activePlatform,
        trailingAction: _RefreshActionButton(
          onRefresh: () =>
              ref.read(authProvider.notifier).refreshSubscribedAlbums(),
          doneToast: '已刷新收藏专辑',
        ),
        customSliver: PlatformGroupedCollectionBody(
          loggedInPlatforms: loggedInPlatforms,
          emptyHint: '暂无收藏专辑',
          sections: {
            for (final platform in loggedInPlatforms)
              platform: (cardWidth) => [
                    for (final album in auth.subscribedAlbumsFor(platform))
                      AlbumCard(
                        album: album,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openAlbumItem(album),
                      ),
                  ],
          },
        ),
        cardBuilder: (_) => const [],
      );
    }

    final targetPlatform =
        aggregationMode && sectionPlatform != null
            ? sectionPlatform
            : activePlatform;
    final isLoggedIn = auth.isPlatformLoggedIn(targetPlatform);
    final albums = auth.subscribedAlbumsFor(targetPlatform);

    return CollectionGridPage(
      title: '我收藏的专辑',
      subtitle: isLoggedIn
          ? '${targetPlatform.label} · ${albums.length} 张收藏专辑'
          : '登录后查看你收藏的${targetPlatform.label}专辑',
      loggedOutHint: '请先登录${targetPlatform.label}账号查看你收藏的专辑',
      emptyHint: '暂无收藏专辑',
      isLoggedIn: isLoggedIn,
      loginPlatform: targetPlatform,
      trailingAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (aggregationMode && auth.loggedInPlatforms.length > 1) ...[
            OutlinedButton(
              onPressed: () => ref
                  .read(navigationProvider.notifier)
                  .setSectionPlatform(null),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: p.divider),
                foregroundColor: p.textPrimary,
              ),
              child: const Text('查看全部平台'),
            ),
            const SizedBox(width: 8),
          ],
          _RefreshActionButton(
            onRefresh: () => ref
                .read(authProvider.notifier)
                .refreshSubscribedAlbums(targetPlatform),
            doneToast: '已刷新收藏专辑',
          ),
        ],
      ),
      cardBuilder: (cardWidth) => [
        for (final album in albums)
          AlbumCard(
            album: album,
            width: cardWidth,
            onTap: () => ref
                .read(navigationProvider.notifier)
                .openAlbumItem(album),
          ),
      ],
    );
  }
}
