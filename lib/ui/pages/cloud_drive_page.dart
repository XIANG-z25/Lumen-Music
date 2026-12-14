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
import '../../theme/apple_music_theme.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';
import 'login_dialog.dart';

class CloudDrivePage extends ConsumerStatefulWidget {
  const CloudDrivePage({super.key});

  @override
  ConsumerState<CloudDrivePage> createState() => _CloudDrivePageState();
}

class _CloudDrivePageState extends ConsumerState<CloudDrivePage> {
  final TextEditingController _filterCtrl = TextEditingController();
  String _query = '';
  bool _deleting = false;

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _openLogin() async {
    final loggedIn = await showDialog<bool>(
      context: context,
      builder: (_) => const LoginDialog(
        initialPlatform: MusicPlatform.netease,
      ),
    );
    if (loggedIn == true && mounted) {
      ref.invalidate(cloudDriveProvider);
    }
  }

  Future<void> _confirmRemoveFromCloud(CloudSongItem item) async {
    if (_deleting) return;
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: p.accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          '从云盘移除歌曲',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          '确定将「${item.song.name}」从网易云音乐云盘中永久移除吗？',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.92)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: p.accent,
            ),
            child: const Text(
              '确认移除',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      final res =
          await NeteaseClient.instance.deleteCloudSongs([item.song.id]);
      if (!mounted) return;
      if (res.ok) {
        ref.invalidate(cloudDriveProvider);
        showAppToast(context, '已从云盘移除「${item.song.name}」');
      } else {
        showAppToast(context, res.error ?? '移除云盘歌曲失败');
      }
    } finally {
      if (mounted) {
        setState(() => _deleting = false);
      }
    }
  }

  List<CloudSongItem> _filterItems(List<CloudSongItem> items) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((item) {
      return item.song.name.toLowerCase().contains(q) ||
          item.song.artistNames.toLowerCase().contains(q) ||
          item.song.album.name.toLowerCase().contains(q) ||
          item.fileName.toLowerCase().contains(q);
    }).toList();
  }

  String _badgeForItem(CloudSongItem item, bool isDownloaded) {
    final quality = item.qualityBadge;
    if (isDownloaded) {
      return quality.isNotEmpty ? '已下载 · $quality' : '已下载';
    }
    return quality;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final auth = ref.watch(authProvider);
    final isNeteaseLoggedIn = auth.isPlatformLoggedIn(MusicPlatform.netease);
    final cloudAsync = ref.watch(cloudDriveProvider);
    final localMusic = ref.watch(localMusicProvider);
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    final cloudData = cloudAsync.asData?.value ?? const CloudDriveData();
    final filteredItems = _filterItems(cloudData.items);
    final playableSongs = filteredItems.map((e) => e.song).toList();

    return CustomScrollView(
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '我的云盘',
                            style: TextStyle(
                              fontSize: isMobile ? 28 : 32,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isNeteaseLoggedIn
                                ? '${cloudData.items.length} 首云盘歌曲'
                                : '登录后同步网易云音乐云盘曲库',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isNeteaseLoggedIn) ...[
                      if (cloudAsync.isLoading)
                        const Padding(
                          padding: EdgeInsets.only(right: 10),
                          child: CupertinoActivityIndicator(radius: 9),
                        ),
                      IconButton(
                        tooltip: '刷新云盘歌曲',
                        onPressed: () => ref.invalidate(cloudDriveProvider),
                        icon: Icon(
                          CupertinoIcons.refresh,
                          size: 18,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                if (auth.isLoggedIn && cloudData.maxSizeBytes > 0) ...[
                  const SizedBox(height: 14),
                  _CloudStorageCard(data: cloudData),
                ],
                if (auth.isLoggedIn && cloudData.items.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: playableSongs.isEmpty
                            ? null
                            : () => ref
                                .read(playerProvider.notifier)
                                .playQueue(playableSongs, initialIndex: 0),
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
                        onPressed: playableSongs.isEmpty
                            ? null
                            : () {
                                final shuffled = List.of(playableSongs)
                                  ..shuffle();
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
                      SizedBox(
                        width: isMobile ? double.infinity : 250,
                        height: 36,
                        child: TextField(
                          controller: _filterCtrl,
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(fontSize: 13, color: p.textPrimary),
                          decoration: InputDecoration(
                            hintText: '搜索云盘歌名 / 歌手 / 专辑',
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: p.textTertiary,
                            ),
                            prefixIcon: Icon(
                              CupertinoIcons.search,
                              size: 15,
                              color: p.textSecondary,
                            ),
                            suffixIcon: _query.isNotEmpty
                                ? IconButton(
                                    icon: Icon(
                                      CupertinoIcons.clear_circled_solid,
                                      size: 15,
                                      color: p.textTertiary,
                                    ),
                                    onPressed: () {
                                      _filterCtrl.clear();
                                      setState(() => _query = '');
                                    },
                                  )
                                : null,
                            contentPadding: EdgeInsets.zero,
                            filled: true,
                            fillColor: p.surfaceElevated,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: p.divider),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: p.divider),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  BorderSide(color: p.accent, width: 1.2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Divider(color: p.divider, height: 1),
              ],
            ),
          ),
        ),
        if (!isNeteaseLoggedIn)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _CloudMessageState(
              icon: CupertinoIcons.cloud_fill,
              title: '登录后访问网易云音乐云盘',
              subtitle: '同步你上传的私人无损音频，支持跨端播放、歌词与本地下载',
              actionLabel: '立即登录',
              onAction: _openLogin,
            ),
          )
        else if (cloudAsync.isLoading && !cloudAsync.hasValue)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoActivityIndicator(radius: 13),
                  SizedBox(height: 12),
                  Text('正在同步网易云音乐云盘...'),
                ],
              ),
            ),
          )
        else if (cloudAsync.hasError && !cloudAsync.hasValue)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _CloudMessageState(
              icon: CupertinoIcons.exclamationmark_triangle,
              title: '云盘加载失败',
              subtitle: '${cloudAsync.error}',
              actionLabel: '重试',
              onAction: () => ref.invalidate(cloudDriveProvider),
            ),
          )
        else if (cloudData.items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _CloudMessageState(
              icon: CupertinoIcons.cloud,
              title: '云盘中还没有歌曲',
              subtitle: '在网易云音乐官方端上传的音频会自动同步显示在这里',
            ),
          )
        else if (filteredItems.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _CloudMessageState(
              icon: CupertinoIcons.search,
              title: '没有匹配的云盘歌曲',
              subtitle: '换个关键词试试看',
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
              itemCount: filteredItems.length,
              itemBuilder: (context, index) {
                final item = filteredItems[index];
                final song = item.song;
                final isDownloaded = localMusic.isDownloaded(
                  song.id,
                  uniqueKey: song.uniqueKey,
                );
                final badge = _badgeForItem(item, isDownloaded);

                return SongRow(
                  index: index,
                  song: song,
                  isPlaying: currentSongKey == song.uniqueKey,
                  isLiked: auth.isSongLiked(song),
                  badgeText: badge.isEmpty ? null : badge,
                  onTap: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(playableSongs, initialIndex: index),
                  onToggleLike: item.isMatched && isNeteaseLoggedIn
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
                    onRemoveFromCloud: () => _confirmRemoveFromCloud(item),
                  ),
                  onMorePressed: (pos) => showSongContextMenu(
                    context: context,
                    ref: ref,
                    globalPosition: pos,
                    song: song,
                    onRemoveFromCloud: () => _confirmRemoveFromCloud(item),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _CloudStorageCard extends StatelessWidget {
  final CloudDriveData data;

  const _CloudStorageCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pct = (data.usageRatio * 100).toStringAsFixed(1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.cloud_fill, size: 16, color: p.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '云盘容量：已用 ${data.formattedUsedSize} / ${data.formattedMaxSize}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: data.usageRatio,
              minHeight: 5,
              backgroundColor: p.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(p.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloudMessageState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _CloudMessageState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: p.textTertiary),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: Colors.white,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
