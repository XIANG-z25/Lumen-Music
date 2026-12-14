import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/playlist_card.dart';
import 'login_dialog.dart';

/// iOS Apple Music-style Library home page with grouped rows and a recent
/// playlists/albums preview grid.
class MobileLibraryHomePage extends ConsumerWidget {
  const MobileLibraryHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final local = ref.watch(localMusicProvider);
    final cloudCount = auth.isLoggedIn
        ? ref.watch(cloudDriveProvider).asData?.value.items.length
        : null;
    final hPad = responsiveHorizontalPadding(context);

    final localCount =
        local.downloadedTracks.length + local.scannedTracks.length;
    final previewPlaylists = [
      ...auth.createdPlaylists,
      ...auth.subscribedPlaylists,
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
      children: [
        Row(
          children: [
            Text(
              '资料库',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                color: p.textPrimary,
              ),
            ),
            const Spacer(),
            MobileAccountAvatarButton(auth: auth),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: p.surfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.divider),
          ),
          child: Column(
            children: [
              _LibraryMenuRow(
                icon: CupertinoIcons.heart_fill,
                label: '我喜欢的音乐',
                onTap: () {
                  final fav = auth.favoritePlaylist;
                  if (fav != null) {
                    ref
                        .read(navigationProvider.notifier)
                        .openPlaylist(fav.id, title: fav.name);
                  } else {
                    showDialog<bool>(
                      context: context,
                      builder: (_) => const LoginDialog(),
                    );
                  }
                },
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: CupertinoIcons.music_albums_fill,
                label: '我创建的歌单',
                countText: auth.isLoggedIn
                    ? '${auth.createdPlaylists.length}'
                    : null,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.createdPlaylists),
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: CupertinoIcons.music_note_list,
                label: '我收藏的歌单',
                countText: auth.isLoggedIn
                    ? '${auth.subscribedPlaylists.length}'
                    : null,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.subscribedPlaylists),
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: Icons.album_rounded,
                label: '我收藏的专辑',
                countText: auth.isLoggedIn
                    ? '${auth.subscribedAlbums.length}'
                    : null,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.subscribedAlbums),
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: CupertinoIcons.clock_fill,
                label: '最近播放',
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.recentPlayed),
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: CupertinoIcons.folder_fill,
                label: '本地音乐',
                countText: localCount > 0 ? '$localCount' : null,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.localMusic),
              ),
              Divider(color: p.divider, height: 1, indent: 50),
              _LibraryMenuRow(
                icon: CupertinoIcons.cloud_fill,
                label: '我的云盘',
                countText: cloudCount != null ? '$cloudCount' : null,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .pushSection(AppSection.cloudDrive),
              ),
            ],
          ),
        ),
        if (!auth.isLoggedIn) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.divider),
            ),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.person_crop_circle,
                  size: 30,
                  color: p.accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '登录网易云账号同步自建歌单、收藏歌单、收藏专辑与红心歌曲',
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    builder: (_) => const LoginDialog(),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('登录'),
                ),
              ],
            ),
          ),
        ],
        if (previewPlaylists.isNotEmpty || auth.subscribedAlbums.isNotEmpty) ...[
          const SizedBox(height: 26),
          Text(
            '最近同步',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cardWidth = responsiveGridCardWidth(constraints.maxWidth);
              return Wrap(
                spacing: 10,
                runSpacing: 14,
                children: [
                  for (final pl in previewPlaylists.take(6))
                    PlaylistCard(
                      playlist: pl,
                      width: cardWidth,
                      onTap: () => ref
                          .read(navigationProvider.notifier)
                          .openPlaylist(pl.id, title: pl.name),
                    ),
                  for (final al in auth.subscribedAlbums.take(4))
                    AlbumCard(
                      album: al,
                      width: cardWidth,
                      onTap: () => ref
                          .read(navigationProvider.notifier)
                          .openAlbum(al.id, title: al.name),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class MobileAccountAvatarButton extends ConsumerWidget {
  final AuthState auth;

  const MobileAccountAvatarButton({super.key, required this.auth});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final avatarUrl = auth.user?.avatarUrl ?? '';
    return GestureDetector(
      onTap: () => ref.read(navigationProvider.notifier).openSettings(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (auth.isLoggedIn && avatarUrl.isNotEmpty)
            CircleAvatar(
              radius: 17,
              backgroundColor: p.surfaceElevated,
              backgroundImage: NeteaseNetworkImage(avatarUrl),
            )
          else
            CircleAvatar(
              radius: 17,
              backgroundColor: p.surfaceElevated,
              child: Icon(
                CupertinoIcons.person_fill,
                size: 18,
                color: p.accent,
              ),
            ),
        ],
      ),
    );
  }
}

class _LibraryMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? countText;
  final VoidCallback onTap;

  const _LibraryMenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.countText,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: p.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
            ),
            if (countText != null) ...[
              Text(
                countText!,
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: p.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
