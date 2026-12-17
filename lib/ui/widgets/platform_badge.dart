import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../theme/apple_music_theme.dart';

/// Compact single-letter platform badge (`W` = NetEase, `Q` = QQ, `K` = Kugou).
/// Rendered in its own pill so it never merges visually with song titles or artists.
class PlatformBadge extends StatelessWidget {
  final MusicPlatform platform;
  final bool compact;
  final bool solid;

  const PlatformBadge({
    super.key,
    required this.platform,
    this.compact = false,
    this.solid = false,
  });

  @override
  Widget build(BuildContext context) {
    final badgeColor = Color(platform.colorValue);
    if (solid) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 6,
          vertical: compact ? 1.5 : 2,
        ),
        decoration: BoxDecoration(
          color: badgeColor.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Text(
          platform.code,
          style: TextStyle(
            fontSize: compact ? 9.5 : 10.5,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            height: 1.05,
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        platform.code,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10.5,
          fontWeight: FontWeight.w800,
          color: badgeColor,
          height: 1.05,
        ),
      ),
    );
  }
}

/// Full platform pill badge showing code + platform label (e.g. `W 网易云音乐`).
class PlatformLabelChip extends StatelessWidget {
  final MusicPlatform platform;
  final bool compact;

  const PlatformLabelChip({
    super.key,
    required this.platform,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final badgeColor = Color(platform.colorValue);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: p.textPrimary.withValues(alpha: p.isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            platform.code,
            style: TextStyle(
              fontSize: compact ? 10.5 : 11.5,
              fontWeight: FontWeight.w800,
              color: badgeColor,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            platform.label,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Leaves out the badge of the one platform in use, where it says nothing.
/// Without this ancestor every badge is shown.
class PlatformBadgeScope extends InheritedWidget {
  final MusicPlatform? onlyPlatform;

  const PlatformBadgeScope({
    super.key,
    required this.onlyPlatform,
    required super.child,
  });

  static bool shows(BuildContext context, MusicPlatform platform) =>
      context
          .dependOnInheritedWidgetOfExactType<PlatformBadgeScope>()
          ?.onlyPlatform !=
      platform;

  @override
  bool updateShouldNotify(PlatformBadgeScope old) =>
      old.onlyPlatform != onlyPlatform;
}
