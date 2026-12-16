import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../theme/apple_music_theme.dart';

/// Displays clickable artist names joined by ` / ` (and an optional clickable
/// trailing album label on compact mobile rows) without stealing taps from blank
/// whitespace around the text.
class ArtistLinksText extends StatefulWidget {
  final List<ArtistItem> artists;
  final String fallbackText;
  final TextStyle style;
  final TextStyle? linkHoverStyle;
  final AlbumItem? trailingAlbum;
  final ValueChanged<ArtistItem>? onArtistTap;
  final ValueChanged<AlbumItem>? onAlbumTap;
  final int maxLines;
  final TextAlign textAlign;

  const ArtistLinksText({
    super.key,
    required this.artists,
    required this.style,
    this.fallbackText = '未知歌手',
    this.linkHoverStyle,
    this.trailingAlbum,
    this.onArtistTap,
    this.onAlbumTap,
    this.maxLines = 1,
    this.textAlign = TextAlign.start,
  });

  @override
  State<ArtistLinksText> createState() => _ArtistLinksTextState();
}

class _ArtistLinksTextState extends State<ArtistLinksText> {
  final List<TapGestureRecognizer> _recognizers = [];
  List<InlineSpan>? _spans;

  @override
  void didUpdateWidget(covariant ArtistLinksText old) {
    super.didUpdateWidget(old);
    // Callbacks are read through `widget` when tapped, so a new closure alone
    // does not invalidate the spans; list rows rebuild far more often than
    // their text changes.
    if (!identical(old.artists, widget.artists) ||
        !identical(old.trailingAlbum, widget.trailingAlbum) ||
        old.fallbackText != widget.fallbackText ||
        old.linkHoverStyle != widget.linkHoverStyle ||
        (old.onArtistTap == null) != (widget.onArtistTap == null) ||
        (old.onAlbumTap == null) != (widget.onAlbumTap == null)) {
      _spans = null;
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  List<InlineSpan> _buildSpans() {
    _disposeRecognizers();

    final spans = <InlineSpan>[];
    if (widget.artists.isEmpty) {
      spans.add(TextSpan(text: widget.fallbackText));
    } else {
      for (var i = 0; i < widget.artists.length; i++) {
        if (i > 0) {
          spans.add(const TextSpan(text: ' / '));
        }
        final artist = widget.artists[i];
        final canTap = artist.hasIdentity && widget.onArtistTap != null;
        if (canTap) {
          final recognizer = TapGestureRecognizer()
            ..onTap = () => widget.onArtistTap?.call(artist);
          _recognizers.add(recognizer);
          spans.add(
            TextSpan(
              text: artist.name,
              recognizer: recognizer,
              mouseCursor: SystemMouseCursors.click,
              style: widget.linkHoverStyle,
            ),
          );
        } else {
          spans.add(TextSpan(text: artist.name));
        }
      }
    }

    final album = widget.trailingAlbum;
    if (album != null && album.name.isNotEmpty) {
      spans.add(const TextSpan(text: ' · '));
      final canTapAlbum = album.hasIdentity && widget.onAlbumTap != null;
      if (canTapAlbum) {
        final recognizer = TapGestureRecognizer()
          ..onTap = () => widget.onAlbumTap?.call(album);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: album.name,
            recognizer: recognizer,
            mouseCursor: SystemMouseCursors.click,
            style: widget.linkHoverStyle,
          ),
        );
      } else {
        spans.add(TextSpan(text: album.name));
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(style: widget.style, children: _spans ??= _buildSpans()),
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.textAlign,
    );
  }
}

/// Shared modal reader for full Artist biographies and Album/Playlist descriptions.
Future<void> showCollectionIntroSheet(
  BuildContext context, {
  required String title,
  String subtitle = '',
  String description = '',
  List<ArtistIntroSection> sections = const [],
}) async {
  final isMobile = isMobileUi(context);
  Widget buildBody(BuildContext ctx) {
    final p = ctx.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: p.accent,
            ),
          ),
        ],
        const SizedBox(height: 14),
        Divider(color: p.divider, height: 1),
        const SizedBox(height: 14),
        if (description.isNotEmpty)
          SelectableText(
            description,
            style: TextStyle(
              fontSize: 14,
              height: 1.6,
              color: p.textPrimary,
            ),
          ),
        for (final sec in sections) ...[
          if (sec.title.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              sec.title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ],
          if (sec.text.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(
              sec.text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.6,
                color: p.textSecondary,
              ),
            ),
          ],
        ],
      ],
    );
  }

  if (isMobile) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final p = sheetCtx.palette;
        return DraggableScrollableSheet(
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, controller) => Container(
            decoration: BoxDecoration(
              color: p.surfaceCard,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
              border: Border(top: BorderSide(color: p.divider)),
            ),
            child: SafeArea(
              top: false,
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: p.textTertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  buildBody(sheetCtx),
                ],
              ),
            ),
          ),
        );
      },
    );
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      final p = dialogCtx.palette;
      return Dialog(
        backgroundColor: p.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: buildBody(dialogCtx),
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('关闭'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
