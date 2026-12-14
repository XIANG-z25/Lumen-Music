import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../theme/apple_music_theme.dart';
import 'album_art.dart';
import 'platform_badge.dart';

class MediaCoverCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final String coverUrl;
  final VoidCallback onTap;
  final double width;
  final MusicPlatform? platform;

  const MediaCoverCard({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.onTap,
    this.subtitle = '',
    this.width = 176,
    this.platform,
  });

  @override
  State<MediaCoverCard> createState() => _MediaCoverCardState();
}

class _MediaCoverCardState extends State<MediaCoverCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isCompact = widget.width < 130;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  AnimatedScale(
                    scale: _hovered ? 1.02 : 1.0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: AlbumArt(
                      url: widget.coverUrl,
                      size: widget.width,
                      borderRadius: isCompact ? 8 : 10,
                      withShadow: true,
                    ),
                  ),
                  if (widget.platform != null)
                    Positioned(
                      left: isCompact ? 6 : 8,
                      top: isCompact ? 6 : 8,
                      child: PlatformBadge(
                        platform: widget.platform!,
                        compact: isCompact,
                        solid: true,
                      ),
                    ),
                  if (_hovered && !isCompact)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.play_fill,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: isCompact ? 6 : 8),
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isCompact ? 12 : 13,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                  height: 1.25,
                ),
              ),
              if (widget.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isCompact ? 11 : 12,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PlaylistCard extends StatelessWidget {
  final PlaylistItem playlist;
  final VoidCallback onTap;
  final double width;

  const PlaylistCard({
    super.key,
    required this.playlist,
    required this.onTap,
    this.width = 176,
  });

  @override
  Widget build(BuildContext context) {
    return MediaCoverCard(
      title: playlist.name,
      subtitle: playlist.creatorName,
      coverUrl: playlist.coverImgUrl,
      width: width,
      platform: playlist.platform,
      onTap: onTap,
    );
  }
}

class AlbumCard extends StatelessWidget {
  final AlbumItem album;
  final VoidCallback onTap;
  final double width;

  const AlbumCard({
    super.key,
    required this.album,
    required this.onTap,
    this.width = 176,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = album.artistName.isNotEmpty
        ? album.artistName
        : (album.trackCount > 0 ? '${album.trackCount} 首歌曲' : '');
    return MediaCoverCard(
      title: album.name,
      subtitle: subtitle,
      coverUrl: album.picUrl,
      width: width,
      platform: album.platform,
      onTap: onTap,
    );
  }
}
