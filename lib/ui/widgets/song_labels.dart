import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../theme/apple_music_theme.dart';

const Color _gold = Color(0xFFC9A04E);

/// Title of a song with its translation behind it in grey.
class SongTitle extends StatelessWidget {
  final SongItem song;
  final bool isCurrent;
  final double fontSize;

  const SongTitle({
    super.key,
    required this.song,
    required this.isCurrent,
    this.fontSize = 16.5,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final note = song.nameNote;
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w400,
      color: isCurrent ? p.accent : p.textPrimary,
    );
    if (note == null || note.isEmpty) {
      return Text(
        song.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        text: song.name,
        children: [
          TextSpan(
            text: ' ($note)',
            style: TextStyle(
              color: isCurrent
                  ? p.accent.withValues(alpha: 0.75)
                  : p.textSecondary,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// Line below the title: what is special about the song, then who and where.
class SongDetails extends StatelessWidget {
  final SongItem song;
  final bool isLiked;
  final bool showAlbum;

  /// Comes before the tags of the song itself.
  final String? extraTag;

  const SongDetails({
    super.key,
    required this.song,
    this.isLiked = false,
    this.showAlbum = true,
    this.extraTag,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final album = song.album.name;
    final hasAlbum =
        showAlbum && !song.isLocal && album.isNotEmpty && album != '未知专辑';
    final extra = extraTag;
    final quality = song.qualityTag;
    return Row(
      children: [
        if (isLiked) ...[
          Icon(CupertinoIcons.heart_fill, size: 12, color: p.accent),
          const SizedBox(width: 5),
        ],
        if (extra != null && extra.isNotEmpty) SongTag(extra, color: p.accent),
        if (song.isVipOnly) SongTag('VIP', color: p.accent),
        if (quality != null) SongTag(quality, color: _gold),
        Expanded(
          child: Text(
            hasAlbum ? '${song.artistNames} - $album' : song.artistNames,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
        ),
      ],
    );
  }
}

class SongTag extends StatelessWidget {
  final String label;
  final Color color;

  const SongTag(this.label, {super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1.5),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.6), width: 0.7),
        borderRadius: BorderRadius.circular(3.5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          height: 1.1,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
