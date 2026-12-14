import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';
import 'album_art.dart';
import 'artist_links.dart';
import 'platform_badge.dart';

class SongRow extends ConsumerStatefulWidget {
  final int index;
  final SongItem song;
  final bool isPlaying;
  final bool isLiked;
  final bool showAlbumColumn;
  final VoidCallback onTap;
  final VoidCallback? onToggleLike;
  final GestureTapUpCallback? onSecondaryTapUp;
  final void Function(Offset globalPosition)? onMorePressed;
  final String? badgeText;

  const SongRow({
    super.key,
    required this.index,
    required this.song,
    required this.isPlaying,
    required this.isLiked,
    this.showAlbumColumn = true,
    required this.onTap,
    this.onToggleLike,
    this.onSecondaryTapUp,
    this.onMorePressed,
    this.badgeText,
  });

  @override
  ConsumerState<SongRow> createState() => _SongRowState();
}

class _SongRowState extends ConsumerState<SongRow> {
  bool _hovered = false;
  bool _albumHovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isCompact = isMobileUi(context);
    final showAlbum = widget.showAlbumColumn && !isCompact;
    final isEven = widget.index.isEven;
    final bgColor = _hovered
        ? p.hoverBg
        : (widget.isPlaying
            ? p.accent.withValues(alpha: 0.12)
            : (isEven ? p.zebraBg : Colors.transparent));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Builder(
        builder: (rowContext) => GestureDetector(
          onTap: widget.onTap,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          onLongPress: widget.onMorePressed == null
              ? null
              : () {
                  final box = rowContext.findRenderObject() as RenderBox?;
                  final pos = box != null
                      ? box.localToGlobal(
                          Offset(box.size.width / 2, box.size.height / 2),
                        )
                      : Offset.zero;
                  widget.onMorePressed!(pos);
                },
          child: Container(
            height: isCompact ? 58 : 54,
            padding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 14),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                if (!isCompact) ...[
                  SizedBox(
                    width: 32,
                    child: Center(
                      child: _hovered || widget.isPlaying
                          ? Icon(
                              widget.isPlaying
                                  ? CupertinoIcons.speaker_2_fill
                                  : CupertinoIcons.play_fill,
                              size: 14,
                              color: widget.isPlaying ? p.accent : p.textPrimary,
                            )
                          : Text(
                              '${widget.index + 1}',
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textTertiary,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                AlbumArt(
                  url: widget.song.coverUrl,
                  size: isCompact ? 42 : 38,
                  borderRadius: 6,
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 5,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isCompact ? 14.5 : 13.5,
                                fontWeight: FontWeight.w500,
                                color: widget.isPlaying
                                    ? p.accent
                                    : p.textPrimary,
                              ),
                            ),
                          ),
                          if (widget.song.isVipOnly) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: p.accent.withValues(alpha: 0.7),
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                'VIP',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ],
                          if (widget.badgeText != null &&
                              widget.badgeText!.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: p.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                widget.badgeText!,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      ArtistLinksText(
                        artists: widget.song.artists,
                        fallbackText: widget.song.artistNames,
                        trailingAlbum:
                            (!showAlbum && !widget.song.isLocal) ? widget.song.album : null,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                        onArtistTap: widget.song.isLocal
                            ? null
                            : (artist) => ref
                                .read(navigationProvider.notifier)
                                .openArtistItem(artist),
                        onAlbumTap: widget.song.isLocal
                            ? null
                            : (album) => ref
                                .read(navigationProvider.notifier)
                                .openAlbumItem(album),
                      ),
                    ],
                  ),
                ),
                if (showAlbum) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 4,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: widget.song.album.hasIdentity && !widget.song.isLocal
                          ? MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onEnter: (_) =>
                                  setState(() => _albumHovered = true),
                              onExit: (_) =>
                                  setState(() => _albumHovered = false),
                              child: GestureDetector(
                                onTap: () => ref
                                    .read(navigationProvider.notifier)
                                    .openAlbumItem(widget.song.album),
                                child: Text(
                                  widget.song.album.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: _albumHovered
                                        ? p.textPrimary
                                        : p.textSecondary,
                                    decoration: _albumHovered
                                        ? TextDecoration.underline
                                        : TextDecoration.none,
                                  ),
                                ),
                              ),
                            )
                          : Text(
                              widget.song.album.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textSecondary,
                              ),
                            ),
                    ),
                  ),
                ],
                SizedBox(width: isCompact ? 6 : 12),
                if (!widget.song.isLocal) ...[
                  PlatformBadge(
                    platform: widget.song.platform,
                    compact: isCompact,
                  ),
                  SizedBox(width: isCompact ? 2 : 6),
                ],
                if (widget.onToggleLike != null)
                  IconButton(
                    onPressed: widget.onToggleLike,
                    splashRadius: 16,
                    visualDensity: isCompact
                        ? VisualDensity.compact
                        : VisualDensity.standard,
                    icon: Icon(
                      widget.isLiked
                          ? CupertinoIcons.heart_fill
                          : CupertinoIcons.heart,
                      size: isCompact ? 17 : 15,
                      color: widget.isLiked
                          ? p.accent
                          : (isCompact
                              ? p.textTertiary
                              : (_hovered
                                  ? p.textSecondary
                                  : Colors.transparent)),
                    ),
                  ),
                if (widget.onMorePressed != null)
                  Builder(
                    builder: (btnCtx) => IconButton(
                      onPressed: () {
                        final box = btnCtx.findRenderObject() as RenderBox?;
                        if (box != null) {
                          final pos = box.localToGlobal(
                            Offset(box.size.width / 2, box.size.height),
                          );
                          widget.onMorePressed!(pos);
                        }
                      },
                      splashRadius: 16,
                      visualDensity: isCompact
                          ? VisualDensity.compact
                          : VisualDensity.standard,
                      tooltip: '更多操作',
                      icon: Icon(
                        CupertinoIcons.ellipsis,
                        size: isCompact ? 18 : 15,
                        color: isCompact
                            ? p.textSecondary
                            : (_hovered ? p.textSecondary : Colors.transparent),
                      ),
                    ),
                  ),
                if (!isCompact)
                  SizedBox(
                    width: 48,
                    child: Text(
                      formatDuration(widget.song.duration),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
