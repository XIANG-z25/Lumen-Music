import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/playlist_card.dart';
import '../widgets/song_context_menu.dart';
import 'login_dialog.dart';

class CollectionGridPage extends ConsumerWidget {
  final String title;
  final String subtitle;
  final String loggedOutHint;
  final String emptyHint;
  final bool isLoggedIn;
  final Widget? trailingAction;
  final List<Widget> Function(double cardWidth) cardBuilder;

  const CollectionGridPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.loggedOutHint,
    required this.emptyHint,
    required this.isLoggedIn,
    required this.cardBuilder,
    this.trailingAction,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    return ListView(
      padding: EdgeInsets.fromLTRB(
        hPad,
        canGoBack ? 10 : (isMobile ? 16 : 24),
        hPad,
        isMobile ? 136 : 48,
      ),
      children: [
        if (canGoBack)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => ref.read(navigationProvider.notifier).goBack(),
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
          spacing: 12,
          runSpacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: isMobile ? 28 : 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                ),
              ],
            ),
            if (isLoggedIn)
              ?trailingAction
            else
              FilledButton.icon(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => const LoginDialog(),
                ),
                icon: const Icon(CupertinoIcons.person_crop_circle, size: 16),
                label: const Text('登录账号'),
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: Colors.white,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Divider(color: p.divider, height: 1),
        const SizedBox(height: 22),
        if (!isLoggedIn)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text(
                loggedOutHint,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 14),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final cardWidth = responsiveGridCardWidth(constraints.maxWidth);
              final cards = cardBuilder(cardWidth);
              if (cards.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text(
                      emptyHint,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 14),
                    ),
                  ),
                );
              }
              return Wrap(
                spacing: isMobile ? 10 : 20,
                runSpacing: isMobile ? 14 : 24,
                children: cards,
              );
            },
          ),
      ],
    );
  }
}

class CreatedPlaylistsPage extends ConsumerWidget {
  const CreatedPlaylistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final playlists = auth.createdPlaylists;

    return CollectionGridPage(
      title: '我创建的歌单',
      subtitle: auth.isLoggedIn
          ? '${playlists.length} 个自建歌单'
          : '登录后查看并管理你创建的歌单',
      loggedOutHint: '请先登录网易云账号查看你创建的歌单',
      emptyHint: '暂无自建歌单，点击右上角「新建歌单」创建一个吧',
      isLoggedIn: auth.isLoggedIn,
      trailingAction: FilledButton.icon(
        onPressed: () async {
          final name = await showCreatePlaylistDialog(context);
          if (name == null || name.trim().isEmpty) return;
          final res = await ref
              .read(authProvider.notifier)
              .createPlaylist(name);
          if (context.mounted) {
            showAppToast(context, res.message);
          }
        },
        icon: const Icon(CupertinoIcons.plus, size: 15),
        label: const Text('新建歌单'),
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 10,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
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
