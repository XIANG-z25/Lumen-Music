import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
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
    final auth = ref.watch(authProvider);
    final playlists = auth.subscribedPlaylists;

    return CollectionGridPage(
      title: '我收藏的歌单',
      subtitle: auth.isLoggedIn
          ? '${playlists.length} 个收藏歌单'
          : '登录后查看你收藏的网易云歌单',
      loggedOutHint: '请先登录网易云账号查看你收藏的歌单',
      emptyHint: '暂无收藏歌单',
      isLoggedIn: auth.isLoggedIn,
      trailingAction: _RefreshActionButton(
        onRefresh: () => ref.read(authProvider.notifier).refreshPlaylists(),
        doneToast: '已刷新收藏歌单',
      ),
      cardBuilder: (cardWidth) => [
        for (final item in playlists)
          PlaylistCard(
            playlist: item,
            width: cardWidth,
            onTap: () => ref
                .read(navigationProvider.notifier)
                .openPlaylist(item.id, title: item.name),
          ),
      ],
    );
  }
}

class SubscribedAlbumsPage extends ConsumerWidget {
  const SubscribedAlbumsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final albums = auth.subscribedAlbums;

    return CollectionGridPage(
      title: '我收藏的专辑',
      subtitle: auth.isLoggedIn
          ? '${albums.length} 张收藏专辑'
          : '登录后查看你收藏的网易云专辑',
      loggedOutHint: '请先登录网易云账号查看你收藏的专辑',
      emptyHint: '暂无收藏专辑',
      isLoggedIn: auth.isLoggedIn,
      trailingAction: _RefreshActionButton(
        onRefresh: () =>
            ref.read(authProvider.notifier).refreshSubscribedAlbums(),
        doneToast: '已刷新收藏专辑',
      ),
      cardBuilder: (cardWidth) => [
        for (final album in albums)
          AlbumCard(
            album: album,
            width: cardWidth,
            onTap: () => ref
                .read(navigationProvider.notifier)
                .openAlbum(album.id, title: album.name),
          ),
      ],
    );
  }
}
