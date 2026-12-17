import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/queue_source.dart';
import '../../providers/recent_play_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../../theme/phone_text_scale.dart';
import 'platform_badge.dart';
import 'save_actions.dart';
import 'song_labels.dart';

/// What plays next and what has been played, as a sheet on phones and as a
/// side panel on desktops.
class QueueDrawer extends ConsumerStatefulWidget {
  const QueueDrawer({super.key});

  @override
  ConsumerState<QueueDrawer> createState() => _QueueDrawerState();
}

class _QueueDrawerState extends ConsumerState<QueueDrawer> {
  bool _showHistory = false;

  void _save() {
    if (_showHistory) {
      saveAsNewPlaylist(
        context,
        ref,
        songs: ref.read(recentPlayedSongsProvider),
        suggestedName: datedName('历史播放'),
      );
      return;
    }
    final state = ref.read(playerProvider);
    final sources = {
      for (final song in state.queue) state.sources[song.uniqueKey],
    };
    final source = sources.length == 1 ? sources.first : null;
    saveAsNewPlaylist(
      context,
      ref,
      songs: state.queue,
      suggestedName: source?.target != null
          ? source!.title
          : datedName(source?.title ?? '待播清单'),
    );
  }

  Future<void> _clear() async {
    final history = _showHistory;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ThemePalette.ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          history ? '清空历史播放？' : '清空待播清单？',
          style: const TextStyle(
            fontSize: 18,
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          history ? '「最近播放」里的记录也会一起清空。' : '正在播放的歌会继续播完。',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.8),
            ),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (history) {
      await ref.read(recentPlayProvider.notifier).clearHistory();
    } else {
      ref.read(playerProvider.notifier).clearQueue();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isMobile = isMobileUi(context);
    final queueLength = ref.watch(playerProvider.select((s) => s.queue.length));
    final isEmpty = _showHistory
        ? ref.watch(recentPlayedSongsProvider.select((s) => s.isEmpty))
        : queueLength == 0;

    return Container(
      width: isMobile ? double.infinity : 320,
      decoration: BoxDecoration(
        color: isMobile && !p.isDark ? p.windowBg : p.sidebarBg,
        border:
            isMobile ? null : Border(left: BorderSide(color: p.divider)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            if (isMobile) ...[
              const SizedBox(height: 10),
              const SheetGrabber(),
            ],
            Padding(
              padding: EdgeInsets.fromLTRB(20, isMobile ? 12 : 16, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          _Tab(
                            label: '当前播放',
                            count: queueLength,
                            selected: !_showHistory,
                            onTap: () => setState(() => _showHistory = false),
                          ),
                          SizedBox(width: isMobile ? 22 : 12),
                          _Tab(
                            label: '历史播放',
                            selected: _showHistory,
                            onTap: () => setState(() => _showHistory = true),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _HeaderButton(
                    icon: Icons.playlist_add_check_rounded,
                    size: 27,
                    tooltip: '收藏歌单',
                    onTap: isEmpty ? null : _save,
                  ),
                  _HeaderButton(
                    icon: CupertinoIcons.trash,
                    size: 20,
                    tooltip: '清空',
                    onTap: isEmpty ? null : _clear,
                  ),
                  if (!isMobile)
                    _HeaderButton(
                      icon: CupertinoIcons.xmark,
                      size: 15,
                      tooltip: '关闭',
                      onTap: () => ref
                          .read(navigationProvider.notifier)
                          .toggleQueueDrawer(false),
                    ),
                ],
              ),
            ),
            if (!_showHistory) const _SourceLine(),
            Expanded(
              child: isEmpty
                  ? Center(
                      child: Text(
                        _showHistory ? '还没有播放记录' : '队列为空',
                        style: TextStyle(color: p.textTertiary),
                      ),
                    )
                  : RepaintBoundary(
                      child: ClipRect(
                        child: _showHistory
                            ? const _HistoryList()
                            : const _QueueList(),
                      ),
                    ),
            ),
            const _ModeButtons(),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
    this.count,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.textPrimary : p.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: isMobileUi(context) ? 19 : 15,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (count != null && count! > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final String tooltip;
  final VoidCallback? onTap;

  const _HeaderButton({
    required this.icon,
    required this.size,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      constraints: BoxConstraints(
        minWidth: isMobileUi(context) ? 46 : 36,
        minHeight: 44,
      ),
      padding: EdgeInsets.zero,
      icon: Icon(
        icon,
        size: size,
        color: onTap == null ? p.textTertiary : p.textPrimary,
      ),
    );
  }
}

void _openSource(BuildContext context, WidgetRef ref, QueueSource source) {
  final nav = ref.read(navigationProvider.notifier);
  if (isMobileUi(context)) nav.toggleQueueDrawer(false);
  nav.openSource(source);
}

QueueSource? _currentSource(PlayerState state) =>
    state.sources[state.currentSong?.uniqueKey];

/// Names the playlist the current song came from, and leads there.
class _SourceLine extends ConsumerWidget {
  const _SourceLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final source = ref.watch(playerProvider.select(_currentSource));
    if (source == null) return const SizedBox(height: 4);
    return Semantics(
      container: true,
      button: true,
      label: '打开${source.kind}「${source.title}」',
      onTap: () => _openSource(context, ref, source),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _openSource(context, ref, source),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 7, 18, 11),
          child: Row(
            children: [
              Text(
                '来自：',
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
              Flexible(
                child: Text(
                  source.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: p.textPrimary),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.chevron_right,
                size: 12,
                color: p.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shuffle and repeat, with their state written out.
class _ModeButtons extends ConsumerWidget {
  const _ModeButtons();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final (shuffled, repeat) = ref.watch(
      playerProvider.select((s) => (s.isShuffled, s.repeatMode)),
    );
    final player = ref.read(playerProvider.notifier);

    Widget button(IconData icon, String label, bool on, VoidCallback onTap) {
      final color = on ? p.accent : p.textPrimary;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: p.isDark ? p.surfaceElevated : p.surfaceCard,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: color),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        8,
        18,
        12 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Row(
        children: [
          button(
            repeat == PlayRepeatMode.one
                ? CupertinoIcons.repeat_1
                : CupertinoIcons.repeat,
            switch (repeat) {
              PlayRepeatMode.off => '不循环',
              PlayRepeatMode.all => '列表循环',
              PlayRepeatMode.one => '单曲循环',
            },
            repeat == PlayRepeatMode.one,
            player.cycleRepeatMode,
          ),
          const SizedBox(width: 12),
          button(
            CupertinoIcons.shuffle,
            '随机播放',
            shuffled,
            player.toggleShuffle,
          ),
        ],
      ),
    );
  }
}

double _rowExtent(BuildContext context) =>
    scaledExtent(context, 52, text: 24);

/// The queue, opened at the current song. Songs can be dragged by their handle.
class _QueueList extends ConsumerStatefulWidget {
  const _QueueList();

  @override
  ConsumerState<_QueueList> createState() => _QueueListState();
}

class _QueueListState extends ConsumerState<_QueueList> {
  late final ScrollController _controller;
  bool _isReady = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isReady) return;
    _isReady = true;
    _controller = ScrollController(
      // One song above the current one shows that the list goes on upwards.
      initialScrollOffset:
          math.max(0, ref.read(playerProvider).currentIndex - 1) *
              _rowExtent(context),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      if (position.pixels > position.maxScrollExtent) {
        position.jumpTo(position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final currentIndex =
        ref.watch(playerProvider.select((s) => s.currentIndex));
    final sources = ref.watch(playerProvider.select((s) => s.sources));
    final currentSource = ref.watch(playerProvider.select(_currentSource));
    final player = ref.read(playerProvider.notifier);

    // A song can be in the queue more than once, a key may not.
    final seen = <String, int>{};
    final keys = [
      for (final song in queue)
        ValueKey((
          song.uniqueKey,
          seen.update(song.uniqueKey, (n) => n + 1, ifAbsent: () => 0),
        )),
    ];

    return ReorderableListView.builder(
      scrollController: _controller,
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.only(bottom: 8),
      itemExtent: _rowExtent(context),
      itemCount: queue.length,
      onReorderItem: player.moveQueueItem,
      proxyDecorator: (child, _, _) => Material(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
      itemBuilder: (context, index) {
        final song = queue[index];
        final source = sources[song.uniqueKey];
        final isCurrent = index == currentIndex;
        return _SongLine(
          key: keys[index],
          song: song,
          isCurrent: isCurrent,
          onTap: () => player.jumpToIndex(index),
          actions: [
            // The line at the top only speaks for the current song.
            if (source != null && source != currentSource)
              _RowButton(
                icon: CupertinoIcons.music_note_list,
                label: '打开${source.kind}「${source.title}」',
                onTap: () => _openSource(context, ref, source),
              ),
            if (!isCurrent)
              _RowButton(
                icon: CupertinoIcons.xmark,
                label: '移出待播清单',
                onTap: () => player.removeFromQueue(index),
              ),
            ReorderableDragStartListener(
              index: index,
              child: const _RowButton(
                icon: CupertinoIcons.line_horizontal_3,
                label: '拖动排序',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HistoryList extends ConsumerWidget {
  const _HistoryList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(recentPlayedSongsProvider);
    final currentKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      itemExtent: _rowExtent(context),
      itemCount: songs.length,
      itemBuilder: (context, index) => _SongLine(
        song: songs[index],
        isCurrent: songs[index].uniqueKey == currentKey,
        onTap: () =>
            ref.read(playerProvider.notifier).playSong(songs[index]),
      ),
    );
  }
}

/// A song on a single line: what it is called and who it is by.
class _SongLine extends StatelessWidget {
  final SongItem song;
  final bool isCurrent;
  final VoidCallback onTap;
  final List<Widget> actions;

  const _SongLine({
    super.key,
    required this.song,
    required this.isCurrent,
    required this.onTap,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 8),
        child: Row(
          children: [
            if (isCurrent) ...[
              Icon(CupertinoIcons.waveform, size: 17, color: p.accent),
              const SizedBox(width: 7),
            ],
            if (song.isVipOnly) SongTag('VIP', color: p.accent),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: song.name,
                  children: [
                    TextSpan(
                      text: '  ·  ${song.artistNames}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w400,
                  color: isCurrent ? p.accent : p.textPrimary,
                ),
              ),
            ),
            if (!song.isLocal &&
                PlatformBadgeScope.shows(context, song.platform)) ...[
              const SizedBox(width: 6),
              PlatformBadge(platform: song.platform, compact: true),
            ],
            ...actions,
          ],
        ),
      ),
    );
  }
}

class _RowButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _RowButton({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: double.infinity,
          child: Icon(icon, size: 16, color: context.palette.textTertiary),
        ),
      ),
    );
  }
}
