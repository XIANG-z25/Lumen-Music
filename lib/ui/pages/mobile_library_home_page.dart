import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import 'login_dialog.dart';

/// iOS Apple Music-style Library home page supporting both single-platform
/// mode and multi-platform Aggregation Mode.
class MobileLibraryHomePage extends ConsumerWidget {
  const MobileLibraryHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final localCount = ref.watch(
      localMusicProvider.select(
        (s) => s.downloadedTracks.length + s.scannedTracks.length,
      ),
    );
    final neSession = auth.sessionFor(MusicPlatform.netease);
    final kgSession = auth.sessionFor(MusicPlatform.kugou);
    final neCloudCount = neSession != null
        ? ref
            .watch(cloudDriveByPlatformProvider(MusicPlatform.netease))
            .asData
            ?.value
            .items
            .length
        : null;
    final kgCloudCount = kgSession != null
        ? ref
            .watch(cloudDriveByPlatformProvider(MusicPlatform.kugou))
            .asData
            ?.value
            .items
            .length
        : null;
    final cloudCounts = <MusicPlatform, int?>{
      MusicPlatform.netease: neCloudCount,
      MusicPlatform.kugou: kgCloudCount,
    };
    final hPad = responsiveHorizontalPadding(context);

    if (!aggregationMode) {
      return _buildSinglePlatformLibrary(
        context,
        ref,
        p,
        auth,
        activePlatform,
        localCount,
        cloudCounts[activePlatform],
        hPad,
      );
    }

    return _buildAggregatedLibrary(
      context,
      ref,
      p,
      auth,
      localCount,
      cloudCounts,
      hPad,
    );
  }

  Widget _buildSinglePlatformLibrary(
    BuildContext context,
    WidgetRef ref,
    ThemePalette p,
    AuthState auth,
    MusicPlatform platform,
    int localCount,
    int? cloudCount,
    double hPad,
  ) {
    final loggedIn = auth.isPlatformLoggedIn(platform);
    final created = auth.createdPlaylistsFor(platform);
    final subscribed = auth.subscribedPlaylistsFor(platform);
    final albums = auth.subscribedAlbumsFor(platform);
    final fav = auth.favoritePlaylistFor(platform);
    final previewPlaylists = [...created, ...subscribed];

    return ListView(
      key: RouteStorageScope.scrollKey(context, 'lib_home_single'),
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
      children: [
        _buildHeader(context, p, auth, settingsLabel: platform.shortLabel, platform: platform),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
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
                    if (fav != null) {
                      ref.read(navigationProvider.notifier).openPlaylistItem(fav);
                    } else {
                      showDialog<bool>(
                        context: context,
                        builder: (_) => LoginDialog(initialPlatform: platform),
                      );
                    }
                  },
                ),
                Divider(color: p.divider, height: 1, indent: 50),
                _LibraryMenuRow(
                  icon: CupertinoIcons.music_albums_fill,
                  label: '我创建的歌单',
                  countText: loggedIn ? '${created.length}' : null,
                  onTap: () => ref
                      .read(navigationProvider.notifier)
                      .pushSection(AppSection.createdPlaylists),
                ),
                Divider(color: p.divider, height: 1, indent: 50),
                _LibraryMenuRow(
                  icon: CupertinoIcons.music_note_list,
                  label: '我收藏的歌单',
                  countText: loggedIn ? '${subscribed.length}' : null,
                  onTap: () => ref
                      .read(navigationProvider.notifier)
                      .pushSection(AppSection.subscribedPlaylists),
                ),
                Divider(color: p.divider, height: 1, indent: 50),
                _LibraryMenuRow(
                  icon: Icons.album_rounded,
                  label: '我收藏的专辑',
                  countText: loggedIn ? '${albums.length}' : null,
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
                if (platform == MusicPlatform.netease ||
                    platform == MusicPlatform.kugou) ...[
                  Divider(color: p.divider, height: 1, indent: 50),
                  _LibraryMenuRow(
                    icon: CupertinoIcons.cloud_fill,
                    label: '我的云盘',
                    countText: cloudCount != null ? '$cloudCount' : null,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .pushSection(
                          AppSection.cloudDrive,
                          platform: platform,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!loggedIn) ...[
          const SizedBox(height: 20),
          _buildLoginPromptCard(context, p, platform),
        ],
        if (previewPlaylists.isNotEmpty || albums.isNotEmpty) ...[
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
                          .openPlaylistItem(pl),
                    ),
                  for (final al in albums.take(4))
                    AlbumCard(
                      album: al,
                      width: cardWidth,
                      onTap: () => ref
                          .read(navigationProvider.notifier)
                          .openAlbumItem(al),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildAggregatedLibrary(
    BuildContext context,
    WidgetRef ref,
    ThemePalette p,
    AuthState auth,
    int localCount,
    Map<MusicPlatform, int?> cloudCounts,
    double hPad,
  ) {
    final loggedIn = auth.loggedInPlatforms;
    return ListView(
      key: RouteStorageScope.scrollKey(context, 'lib_home_agg'),
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
      children: [
        _buildHeader(context, p, auth, settingsLabel: '聚合模式'),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              color: p.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.divider),
            ),
            child: Column(
              children: [
                _LibraryMenuRow(
                  icon: CupertinoIcons.clock_fill,
                  label: '最近播放（全部平台）',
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
              ],
            ),
          ),
        ),
        if (loggedIn.isEmpty) ...[
          const SizedBox(height: 20),
          _buildLoginPromptCard(context, p, MusicPlatform.netease, multi: true),
        ] else
          for (final plat in loggedIn) ...[
            const SizedBox(height: 20),
            _MobileCollapsiblePlatformSection(
              platform: plat,
              auth: auth,
              cloudCount: cloudCounts[plat],
            ),
          ],
      ],
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ThemePalette p,
    AuthState auth, {
    required String settingsLabel,
    MusicPlatform? platform,
  }) {
    return Row(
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
        const SizedBox(width: 10),
        if (platform != null)
          PlatformLabelChip(platform: platform, compact: true)
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              settingsLabel,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: p.accent,
              ),
            ),
          ),
        const Spacer(),
        MobileAccountAvatarButton(auth: auth),
      ],
    );
  }

  Widget _buildLoginPromptCard(
    BuildContext context,
    ThemePalette p,
    MusicPlatform platform, {
    bool multi = false,
  }) {
    return Container(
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
              multi
                  ? '尚未登录任何音乐平台，点击右上角头像或下方按钮登录网易云 / QQ / 酷狗'
                  : '登录${platform.label}账号同步歌单与红心歌曲',
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => LoginDialog(initialPlatform: platform),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('登录'),
          ),
        ],
      ),
    );
  }
}

class MobileAccountAvatarButton extends ConsumerWidget {
  final AuthState auth;

  const MobileAccountAvatarButton({super.key, required this.auth});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final activePlatform = ref.watch(effectivePlatformProvider);
    final profile = auth.profileFor(activePlatform) ?? auth.user;
    final avatarUrl = profile?.avatarUrl ?? '';
    return GestureDetector(
      onTap: () => showPlatformAccountMenu(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (profile != null && avatarUrl.isNotEmpty)
            CircleAvatar(
              radius: 17,
              backgroundColor: p.surfaceElevated,
              backgroundImage: NeteaseNetworkImage(avatarUrl, decodePx: 120),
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

class _MobileCollapsiblePlatformSection extends ConsumerStatefulWidget {
  final MusicPlatform platform;
  final AuthState auth;
  final int? cloudCount;

  const _MobileCollapsiblePlatformSection({
    required this.platform,
    required this.auth,
    required this.cloudCount,
  });

  @override
  ConsumerState<_MobileCollapsiblePlatformSection> createState() =>
      _MobileCollapsiblePlatformSectionState();
}

class _MobileCollapsiblePlatformSectionState
    extends ConsumerState<_MobileCollapsiblePlatformSection> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final plat = widget.platform;
    final auth = widget.auth;
    final fav = auth.favoritePlaylistFor(plat);
    final created = auth.createdPlaylistsFor(plat);
    final subscribed = auth.subscribedPlaylistsFor(plat);
    final albums = auth.subscribedAlbumsFor(plat);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                PlatformBadge(platform: plat),
                const SizedBox(width: 8),
                Text(
                  plat.label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  auth.profileFor(plat)?.nickname ?? '',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    CupertinoIcons.chevron_right,
                    size: 14,
                    color: p.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_expanded
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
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
                            countText: fav != null && fav.trackCount > 0
                                ? '${fav.trackCount}'
                                : null,
                            onTap: () {
                              if (fav != null) {
                                ref
                                    .read(navigationProvider.notifier)
                                    .openPlaylistItem(fav);
                              }
                            },
                          ),
                          Divider(color: p.divider, height: 1, indent: 50),
                          _LibraryMenuRow(
                            icon: CupertinoIcons.music_albums_fill,
                            label: '我创建的歌单',
                            countText: '${created.length}',
                            onTap: () => ref
                                .read(navigationProvider.notifier)
                                .pushSection(
                                  AppSection.createdPlaylists,
                                  platform: plat,
                                ),
                          ),
                          Divider(color: p.divider, height: 1, indent: 50),
                          _LibraryMenuRow(
                            icon: CupertinoIcons.music_note_list,
                            label: '我收藏的歌单',
                            countText: '${subscribed.length}',
                            onTap: () => ref
                                .read(navigationProvider.notifier)
                                .pushSection(
                                  AppSection.subscribedPlaylists,
                                  platform: plat,
                                ),
                          ),
                          Divider(color: p.divider, height: 1, indent: 50),
                          _LibraryMenuRow(
                            icon: Icons.album_rounded,
                            label: '我收藏的专辑',
                            countText: '${albums.length}',
                            onTap: () => ref
                                .read(navigationProvider.notifier)
                                .pushSection(
                                  AppSection.subscribedAlbums,
                                  platform: plat,
                                ),
                          ),
                          if (plat == MusicPlatform.netease ||
                              plat == MusicPlatform.kugou) ...[
                            Divider(color: p.divider, height: 1, indent: 50),
                            _LibraryMenuRow(
                              icon: CupertinoIcons.cloud_fill,
                              label: '我的云盘',
                              countText: widget.cloudCount != null
                                  ? '${widget.cloudCount}'
                                  : null,
                              onTap: () => ref
                                  .read(navigationProvider.notifier)
                                  .pushSection(
                                    AppSection.cloudDrive,
                                    platform: plat,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _LibraryMenuRow extends StatefulWidget {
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
  State<_LibraryMenuRow> createState() => _LibraryMenuRowState();
}

class _LibraryMenuRowState extends State<_LibraryMenuRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        color: _pressed ? p.hoverBg : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(widget.icon, size: 20, color: p.accent),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
            ),
            if (widget.countText != null) ...[
              Text(
                widget.countText!,
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: p.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
