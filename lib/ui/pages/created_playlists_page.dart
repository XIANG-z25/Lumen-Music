import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import 'login_dialog.dart';

class CollectionGridPage extends ConsumerWidget {
  final String title;
  final String subtitle;
  final String loggedOutHint;
  final String emptyHint;
  final bool isLoggedIn;
  final MusicPlatform? loginPlatform;
  final Widget? trailingAction;
  final Widget? customSliver;
  final List<Widget> Function(double cardWidth) cardBuilder;

  const CollectionGridPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.loggedOutHint,
    required this.emptyHint,
    required this.isLoggedIn,
    required this.cardBuilder,
    this.loginPlatform,
    this.trailingAction,
    this.customSliver,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    Widget message(String text) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 14),
              ),
            ),
          ),
        );

    Widget body() {
      if (!isLoggedIn) return message(loggedOutHint);
      if (customSliver != null) return customSliver!;
      // Card configurations are cheap; only visible rows get inflated.
      return SliverLayoutBuilder(
        builder: (context, constraints) {
          final cards = cardBuilder(
            responsiveGridCardWidth(constraints.crossAxisExtent),
          );
          if (cards.isEmpty) return message(emptyHint);
          return SliverCardGrid(
            itemCount: cards.length,
            itemBuilder: (_, index, _) => cards[index],
          );
        },
      );
    }

    final header = <Widget>[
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
                  builder: (_) => LoginDialog(
                    initialPlatform: loginPlatform ?? MusicPlatform.netease,
                  ),
                ),
                icon: const Icon(CupertinoIcons.person_crop_circle, size: 16),
                label: Text(
                  loginPlatform != null
                      ? '登录${loginPlatform!.label}'
                      : '登录账号',
                ),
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
    ];

    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'collections'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            canGoBack ? 10 : (isMobile ? 16 : 24),
            hPad,
            0,
          ),
          sliver: SliverList.list(children: header),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, isMobile ? 136 : 48),
          sliver: body(),
        ),
      ],
    );
  }
}

/// Sliver with one lazily built cover grid per platform.
class PlatformGroupedCollectionBody extends StatelessWidget {
  final List<MusicPlatform> loggedInPlatforms;
  final Map<MusicPlatform, List<Widget> Function(double cardWidth)> sections;
  final Widget? Function(MusicPlatform platform)? sectionActionBuilder;
  final String emptyHint;

  const PlatformGroupedCollectionBody({
    super.key,
    required this.loggedInPlatforms,
    required this.sections,
    this.sectionActionBuilder,
    required this.emptyHint,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = responsiveGridCardWidth(constraints.crossAxisExtent);
        final builtSections = <(MusicPlatform, List<Widget>)>[];
        for (final platform in loggedInPlatforms) {
          final builder = sections[platform];
          final cards = builder != null ? builder(cardWidth) : const <Widget>[];
          builtSections.add((platform, cards));
        }
        final hasAnyCards = builtSections.any((entry) => entry.$2.isNotEmpty);
        if (!hasAnyCards) {
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  emptyHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 14),
                ),
              ),
            ),
          );
        }

        return SliverMainAxisGroup(
          slivers: [
            for (final entry in builtSections)
              if (entry.$2.isNotEmpty || sectionActionBuilder != null) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        PlatformLabelChip(platform: entry.$1),
                        const SizedBox(width: 8),
                        Text(
                          '${entry.$2.length} 项',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        if (sectionActionBuilder != null)
                          ?sectionActionBuilder!(entry.$1),
                      ],
                    ),
                  ),
                ),
                if (entry.$2.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Text(
                        '该平台暂无内容',
                        style: TextStyle(fontSize: 13, color: p.textTertiary),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 26),
                    sliver: SliverCardGrid(
                      itemCount: entry.$2.length,
                      itemBuilder: (_, index, _) => entry.$2[index],
                    ),
                  ),
              ],
          ],
        );
      },
    );
  }
}

class CreatedPlaylistsPage extends ConsumerWidget {
  const CreatedPlaylistsPage({super.key});

  Future<void> _handleCreate(
    BuildContext context,
    WidgetRef ref,
    MusicPlatform platform,
  ) async {
    final name = await showCreatePlaylistDialog(context);
    if (name == null || name.trim().isEmpty) return;
    final res = await ref
        .read(authProvider.notifier)
        .createPlaylist(name, platform: platform);
    if (context.mounted) {
      showAppToast(context, res.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final sectionPlatform =
        ref.watch(navigationProvider.select((n) => n.sectionPlatform));

    final showAllAggregated =
        aggregationMode && sectionPlatform == null;
    if (showAllAggregated) {
      final loggedInPlatforms = auth.loggedInPlatforms;
      final allCreated = [
        for (final pl in loggedInPlatforms) ...auth.createdPlaylistsFor(pl),
      ];
      return CollectionGridPage(
        title: '我创建的歌单',
        subtitle: auth.isLoggedIn
            ? '${allCreated.length} 个自建歌单（已按平台分组）'
            : '登录后按平台查看并管理你创建的歌单',
        loggedOutHint: '请先登录至少一个音乐平台账号',
        emptyHint: '暂无自建歌单，点击下方或右上角创建歌单',
        isLoggedIn: auth.isLoggedIn,
        loginPlatform: activePlatform,
        trailingAction: FilledButton.icon(
          onPressed: () => _handleCreate(
            context,
            ref,
            loggedInPlatforms.contains(activePlatform)
                ? activePlatform
                : loggedInPlatforms.first,
          ),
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
        customSliver: PlatformGroupedCollectionBody(
          loggedInPlatforms: loggedInPlatforms,
          emptyHint: '暂无自建歌单',
          sectionActionBuilder: (platform) => TextButton.icon(
            onPressed: () => _handleCreate(context, ref, platform),
            icon: const Icon(CupertinoIcons.plus, size: 14),
            label: Text('新建${platform.label}歌单'),
          ),
          sections: {
            for (final platform in loggedInPlatforms)
              platform: (cardWidth) => [
                    for (final item in auth.createdPlaylistsFor(platform))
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
    final playlists = auth.createdPlaylistsFor(targetPlatform);

    return CollectionGridPage(
      title: '我创建的歌单',
      subtitle: isLoggedIn
          ? '${targetPlatform.label} · ${playlists.length} 个自建歌单'
          : '登录后查看并管理你在${targetPlatform.label}创建的歌单',
      loggedOutHint: '请先登录${targetPlatform.label}账号查看你创建的歌单',
      emptyHint: '暂无自建歌单，点击右上角「新建歌单」创建一个吧',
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
          FilledButton.icon(
            onPressed: () => _handleCreate(context, ref, targetPlatform),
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
