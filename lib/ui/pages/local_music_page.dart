import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/system/windows_system_service.dart';
import '../../models/music_models.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';

enum _LocalTab { all, downloaded, scanned }

class LocalMusicPage extends ConsumerStatefulWidget {
  const LocalMusicPage({super.key});

  @override
  ConsumerState<LocalMusicPage> createState() => _LocalMusicPageState();
}

class _LocalMusicPageState extends ConsumerState<LocalMusicPage> {
  _LocalTab _tab = _LocalTab.all;

  Future<void> _showManualPathDialog() async {
    final p = context.palette;
    final ctrl = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text(
          '添加本地文件夹路径',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          cursorColor: Colors.white,
          decoration: InputDecoration(
            hintText: r'例如 D:\Music',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
            filled: true,
            fillColor: Colors.black.withValues(alpha: 0.22),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.35)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.35)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Colors.white, width: 1.5),
            ),
          ),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(ctrl.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: p.accent,
            ),
            child: const Text('扫描导入', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (path == null || path.isEmpty || !mounted) return;
    final res = await ref.read(localMusicProvider.notifier).scanFolder(path);
    if (mounted && res.message.isNotEmpty) {
      showAppToast(context, res.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final local = ref.watch(localMusicProvider);
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));

    final downloadedSongs =
        local.downloadedTracks.map((d) => d.song).toList();
    final scannedSongs = local.scannedTracks;
    final displayedSongs = switch (_tab) {
      _LocalTab.all => [...downloadedSongs, ...scannedSongs],
      _LocalTab.downloaded => downloadedSongs,
      _LocalTab.scanned => scannedSongs,
    };

    final downloadedBadges = <String, String>{
      for (final d in local.downloadedTracks)
        d.song.uniqueKey:
            d.qualityLabel.isNotEmpty ? d.qualityLabel : '已下载',
    };

    final canGoBack = ref.watch(navigationProvider.select((n) => n.canGoBack));
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'local'),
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
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '本地音乐',
                          style: TextStyle(
                            fontSize: isMobile ? 28 : 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '已下载 ${downloadedSongs.length} 首 · 扫描导入 ${scannedSongs.length} 首',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (local.isScanning)
                          const Padding(
                            padding: EdgeInsets.only(right: 4),
                            child: CupertinoActivityIndicator(radius: 10),
                          ),
                        if (Platform.isAndroid)
                          FilledButton.icon(
                            onPressed: local.isScanning
                                ? null
                                : () async {
                                    final res = await ref
                                        .read(localMusicProvider.notifier)
                                        .scanAndroidDeviceAudio();
                                    if (context.mounted &&
                                        res.message.isNotEmpty) {
                                      showAppToast(context, res.message);
                                    }
                                  },
                            icon: const Icon(
                              CupertinoIcons.music_note_list,
                              size: 16,
                            ),
                            label: const Text('扫描手机音乐'),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        FilledButton.icon(
                          onPressed: local.isScanning
                              ? null
                              : () async {
                                  final res = await ref
                                      .read(localMusicProvider.notifier)
                                      .pickAndScanFolder();
                                  if (context.mounted &&
                                      res.message.isNotEmpty) {
                                    showAppToast(context, res.message);
                                  }
                                },
                          icon: const Icon(
                            CupertinoIcons.folder_badge_plus,
                            size: 16,
                          ),
                          label: Text(Platform.isAndroid ? '选择文件夹' : '扫描文件夹导入'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Platform.isAndroid
                                ? p.surfaceElevated
                                : p.accent,
                            foregroundColor:
                                Platform.isAndroid ? p.textPrimary : Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: local.isScanning
                              ? null
                              : () async {
                                  final res = await ref
                                      .read(localMusicProvider.notifier)
                                      .rescanAll();
                                  if (context.mounted &&
                                      res.message.isNotEmpty) {
                                    showAppToast(context, res.message);
                                  }
                                },
                          icon: Icon(
                            CupertinoIcons.arrow_clockwise,
                            size: 15,
                            color: p.textPrimary,
                          ),
                          label: Text(
                            '重新扫描',
                            style: TextStyle(color: p.textPrimary),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: p.divider),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '手动输入文件夹路径',
                          onPressed: _showManualPathDialog,
                          icon: Icon(
                            CupertinoIcons.pencil_ellipsis_rectangle,
                            size: 18,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (local.scannedFolders.isNotEmpty ||
                    local.downloadDirectory.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (local.downloadDirectory.isNotEmpty)
                        ActionChip(
                          avatar: Icon(
                            CupertinoIcons.arrow_down_circle,
                            size: 14,
                            color: p.accent,
                          ),
                          label: Text(
                            '下载目录: ${local.downloadDirectory}',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                          backgroundColor: p.surfaceCard,
                          side: BorderSide(color: p.divider),
                          onPressed: () {
                            if (Platform.isWindows) {
                              WindowsSystemService.revealFile(
                                local.downloadDirectory,
                              );
                            }
                          },
                        ),
                      for (final folder in local.scannedFolders)
                        InputChip(
                          avatar: Icon(
                            CupertinoIcons.folder_fill,
                            size: 13,
                            color: p.accent,
                          ),
                          label: Text(
                            folder,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          ),
                          backgroundColor: p.surfaceCard,
                          side: BorderSide(color: p.divider),
                          deleteIconColor: p.textTertiary,
                          onDeleted: () => ref
                              .read(localMusicProvider.notifier)
                              .removeFolder(folder),
                        ),
                    ],
                  ),
                ],
                if (local.activeDownloads.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const CupertinoActivityIndicator(radius: 8),
                        const SizedBox(width: 10),
                        Text(
                          '正在下载 ${local.activeDownloads.length} 首歌曲...',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _TabChip(
                          label:
                              '全部 (${downloadedSongs.length + scannedSongs.length})',
                          selected: _tab == _LocalTab.all,
                          onTap: () => setState(() => _tab = _LocalTab.all),
                        ),
                        _TabChip(
                          label: '已下载 (${downloadedSongs.length})',
                          selected: _tab == _LocalTab.downloaded,
                          onTap: () =>
                              setState(() => _tab = _LocalTab.downloaded),
                        ),
                        _TabChip(
                          label: '扫描导入 (${scannedSongs.length})',
                          selected: _tab == _LocalTab.scanned,
                          onTap: () => setState(() => _tab = _LocalTab.scanned),
                        ),
                      ],
                    ),
                    if (displayedSongs.isNotEmpty)
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => ref
                                .read(playerProvider.notifier)
                                .playQueue(displayedSongs, initialIndex: 0),
                            icon: const Icon(CupertinoIcons.play_fill, size: 14),
                            label: const Text('播放全部'),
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
                          FilledButton.icon(
                            onPressed: () {
                              final shuffled = List<SongItem>.of(displayedSongs)
                                ..shuffle();
                              ref
                                  .read(playerProvider.notifier)
                                  .playQueue(shuffled, initialIndex: 0);
                            },
                            icon: const Icon(CupertinoIcons.shuffle, size: 14),
                            label: const Text('随机播放'),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.surfaceElevated,
                              foregroundColor: p.accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(color: p.divider, height: 1),
              ],
            ),
          ),
        ),
        if (displayedSongs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Center(
                child: Text(
                  Platform.isAndroid
                      ? '暂无本地歌曲：点击上方「扫描手机音乐」即可导入设备音频，或在歌单中长按/点击 ··· 下载歌曲'
                      : '暂无本地歌曲：可点击右上角「扫描文件夹导入」添加本地音乐，或在歌单中右键下载歌曲',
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
              itemCount: displayedSongs.length,
              itemBuilder: (context, index) {
                final song = displayedSongs[index];
                final isDownloadedItem =
                    downloadedBadges.containsKey(song.uniqueKey);
                final badge = isDownloadedItem
                    ? downloadedBadges[song.uniqueKey]
                    : '本地文件';
                return SongRow(
                  index: index,
                  song: song,
                  isPlaying: currentSongKey == song.uniqueKey,
                  isLiked: false,
                  badgeText: badge,
                  onTap: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(displayedSongs, initialIndex: index),
                  onSecondaryTapUp: (details) => showSongContextMenu(
                    context: context,
                    ref: ref,
                    globalPosition: details.globalPosition,
                    song: song,
                    isLocalList: true,
                    onRemoveLocal: () {
                      if (isDownloadedItem) {
                        ref
                            .read(localMusicProvider.notifier)
                            .deleteDownloadedTrack(song.id);
                      } else {
                        ref
                            .read(localMusicProvider.notifier)
                            .removeScannedTrack(song.id);
                      }
                    },
                  ),
                  onMorePressed: (pos) => showSongContextMenu(
                    context: context,
                    ref: ref,
                    globalPosition: pos,
                    song: song,
                    isLocalList: true,
                    onRemoveLocal: () {
                      if (isDownloadedItem) {
                        ref
                            .read(localMusicProvider.notifier)
                            .deleteDownloadedTrack(song.id);
                      } else {
                        ref
                            .read(localMusicProvider.notifier)
                            .removeScannedTrack(song.id);
                      }
                    },
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _TabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? Colors.white : p.textSecondary,
        ),
      ),
      selected: selected,
      selectedColor: p.accent,
      backgroundColor: p.surfaceCard,
      side: BorderSide(color: selected ? p.accent : p.divider),
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }
}
