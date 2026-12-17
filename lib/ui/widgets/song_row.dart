import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../../theme/phone_text_scale.dart';
import 'album_art.dart';
import 'artist_links.dart';
import 'platform_badge.dart';
import 'song_labels.dart';

const double _compactRowExtent = 66;
const double _regularRowExtent = 54;

/// Fixed height of a [SongRow]; every row in a list has the same extent.
double songRowExtent(BuildContext context) =>
    isMobileUi(context)
        ? scaledExtent(context, _compactRowExtent, text: 42)
        : _regularRowExtent;

/// Lazily built list of [SongRow]s.
///
/// Knowing the extent up front lets the viewport compute scroll offsets without
/// laying out rows, so flings and restoring a deep offset cost the same as a
/// slow scroll.
class SongSliverList extends StatelessWidget {
  final int itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;

  const SongSliverList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return SliverFixedExtentList.builder(
      itemExtent: songRowExtent(context),
      itemCount: itemCount,
      addAutomaticKeepAlives: false,
      itemBuilder: itemBuilder,
    );
  }
}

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
    // Phones mark the current song by its title and on its cover.
    final bgColor = isCompact
        ? null
        : _hovered
            ? p.hoverBg
            : (widget.isPlaying
                ? p.accent.withValues(alpha: 0.12)
                : (widget.index.isEven ? p.zebraBg : null));

    final row = GestureDetector(
      onTap: widget.onTap,
      onSecondaryTapUp: widget.onSecondaryTapUp,
      onLongPress: widget.onMorePressed == null
          ? null
          : () {
              final box = context.findRenderObject() as RenderBox?;
              final pos = box != null
                  ? box.localToGlobal(
                      Offset(box.size.width / 2, box.size.height / 2),
                    )
                  : Offset.zero;
              widget.onMorePressed!(pos);
            },
      child: Container(
        height: songRowExtent(context),
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 0 : 14),
        decoration: isCompact
            // Filled, so that taps between the texts count as well.
            ? const BoxDecoration(color: Colors.transparent)
            : BoxDecoration(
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
                          style: TextStyle(fontSize: 13, color: p.textTertiary),
                        ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (isCompact)
              NowPlayingArt(
                url: widget.song.coverUrl,
                size: 50,
                isCurrent: widget.isPlaying,
              )
            else
              AlbumArt(url: widget.song.coverUrl, size: 38, borderRadius: 6),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isCompact)
                    SongTitle(song: widget.song, isCurrent: widget.isPlaying)
                  else
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: widget.isPlaying ? p.accent : p.textPrimary,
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
                  SizedBox(height: isCompact ? 4 : 2),
                  if (isCompact)
                    // Not links: a finger aiming at the row would often open
                    // the artist instead of playing. The menu has both pages.
                    SongDetails(
                      song: widget.song,
                      isLiked: widget.isLiked,
                      extraTag: widget.badgeText,
                    )
                  else
                    ArtistLinksText(
                      artists: widget.song.artists,
                      fallbackText: widget.song.artistNames,
                      trailingAlbum: (!showAlbum && !widget.song.isLocal)
                          ? widget.song.album
                          : null,
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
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
                          onEnter: (_) => setState(() => _albumHovered = true),
                          onExit: (_) => setState(() => _albumHovered = false),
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
            if (!widget.song.isLocal &&
                PlatformBadgeScope.shows(context, widget.song.platform)) ...[
              PlatformBadge(platform: widget.song.platform, compact: isCompact),
              SizedBox(width: isCompact ? 2 : 6),
            ],
            // On phones the heart is in the menu.
            if (widget.onToggleLike != null && !isCompact)
              IconButton(
                onPressed: widget.onToggleLike,
                splashRadius: 16,
                icon: Icon(
                  widget.isLiked
                      ? CupertinoIcons.heart_fill
                      : CupertinoIcons.heart,
                  size: 15,
                  color: widget.isLiked
                      ? p.accent
                      : (_hovered ? p.textSecondary : Colors.transparent),
                ),
              ),
            if (widget.onMorePressed != null && isCompact)
              _CompactRowButton(
                icon: CupertinoIcons.ellipsis_vertical,
                size: 17,
                color: p.textTertiary,
                label: '更多操作',
                onTap: widget.onMorePressed!,
              )
            else if (widget.onMorePressed != null)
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
                  tooltip: '更多操作',
                  icon: Icon(
                    CupertinoIcons.ellipsis,
                    size: 15,
                    color: _hovered ? p.textSecondary : Colors.transparent,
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
    );

    // Touch rows never hover; skip the mouse annotation on every frame.
    if (isCompact) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: row,
    );
  }
}

/// Touch target for list rows without the Material/Ink/Tooltip machinery of an
/// [IconButton], which made up most of the cost of building a row mid-fling.
class _CompactRowButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final String label;
  final void Function(Offset globalPosition) onTap;

  const _CompactRowButton({
    required this.icon,
    required this.size,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;
          onTap(box.localToGlobal(Offset(box.size.width / 2, box.size.height)));
        },
        child: SizedBox(
          width: 40,
          height: double.infinity,
          child: Icon(icon, size: size, color: color),
        ),
      ),
    );
  }
}
