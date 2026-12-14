import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/apple_music_theme.dart';
import 'adaptive_blur.dart';
import 'album_art.dart';
import 'platform_badge.dart';

class QueueDrawer extends ConsumerWidget {
  final bool darkGlass;

  const QueueDrawer({super.key, this.darkGlass = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final currentIndex =
        ref.watch(playerProvider.select((s) => s.currentIndex));
    final isMobile = isMobileUi(context);
    final useDarkGlass = darkGlass && isMobile;

    final primaryText = useDarkGlass ? Colors.white : p.textPrimary;
    final secondaryText =
        useDarkGlass ? Colors.white.withValues(alpha: 0.65) : p.textSecondary;
    final tertiaryText =
        useDarkGlass ? Colors.white.withValues(alpha: 0.45) : p.textTertiary;
    final dividerColor =
        useDarkGlass ? Colors.white.withValues(alpha: 0.12) : p.divider;
    final activeTileBg = p.accent.withValues(alpha: useDarkGlass ? 0.24 : 0.14);

    final content = Container(
      width: isMobile ? double.infinity : 310,
      decoration: BoxDecoration(
        color: useDarkGlass
            ? const Color(0xFF1A1A1E).withValues(alpha: 0.88)
            : p.sidebarBg,
        border: isMobile
            ? Border(top: BorderSide(color: dividerColor))
            : Border(left: BorderSide(color: dividerColor)),
      ),
      child: Column(
        children: [
          if (isMobile)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 2),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: useDarkGlass
                      ? Colors.white.withValues(alpha: 0.28)
                      : p.textTertiary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              isMobile ? 8 : 16,
              12,
              12,
            ),
            child: Row(
              children: [
                Text(
                  '待播清单',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
                const Spacer(),
                Text(
                  '${queue.length} 首',
                  style: TextStyle(
                    fontSize: 12,
                    color: secondaryText,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () => ref
                      .read(navigationProvider.notifier)
                      .toggleQueueDrawer(false),
                  icon: Icon(
                    CupertinoIcons.xmark,
                    size: 15,
                    color: secondaryText,
                  ),
                ),
              ],
            ),
          ),
          Divider(color: dividerColor, height: 1),
          Expanded(
            child: queue.isEmpty
                ? Center(
                    child: Text(
                      '队列为空',
                      style: TextStyle(color: tertiaryText),
                    ),
                  )
                : RepaintBoundary(
                    child: ClipRect(
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          itemCount: queue.length,
                          itemBuilder: (context, index) {
                            final song = queue[index];
                            final isCurrent = index == currentIndex;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => ref
                                  .read(playerProvider.notifier)
                                  .jumpToIndex(index),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: isCurrent
                                      ? activeTileBg
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    AlbumArt(
                                      url: song.coverUrl,
                                      size: 40,
                                      borderRadius: 6,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            song.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: isCurrent
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: isCurrent
                                                  ? (useDarkGlass
                                                      ? Colors.white
                                                      : p.accent)
                                                  : primaryText,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            song.album.name.isNotEmpty &&
                                                    song.album.name != '未知专辑' &&
                                                    !song.isLocal
                                                ? '${song.artistNames} · ${song.album.name}'
                                                : song.artistNames,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: isCurrent && useDarkGlass
                                                  ? p.accentSoft
                                                  : secondaryText,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!song.isLocal) ...[
                                      const SizedBox(width: 6),
                                      PlatformBadge(
                                        platform: song.platform,
                                        compact: true,
                                      ),
                                    ],
                                    if (isCurrent) ...[
                                      const SizedBox(width: 8),
                                      Icon(
                                        CupertinoIcons.waveform,
                                        size: 16,
                                        color: useDarkGlass
                                            ? p.accentSoft
                                            : p.accent,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
          ),
        ],
      ),
    );

    if (!useDarkGlass) return content;

    return AdaptiveFrostedBlur(
      sigma: 30,
      androidMaxSigma: 20,
      fallbackColor: const Color(0xFF1A1A1E).withValues(alpha: 0.94),
      child: content,
    );
  }
}
