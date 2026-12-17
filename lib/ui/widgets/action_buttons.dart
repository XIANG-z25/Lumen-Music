import 'package:flutter/material.dart';

import '../../theme/apple_music_theme.dart';

/// The main button of a page. Anything next to it should be [filled] = false.
class WideButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool filled;
  final VoidCallback? onTap;

  const WideButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = filled ? Colors.white : p.textPrimary;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            height: 50,
            decoration: BoxDecoration(
              gradient: filled ? p.accentGradient : null,
              color: filled
                  ? null
                  : p.textPrimary.withValues(alpha: p.isDark ? 0.12 : 0.07),
              borderRadius: BorderRadius.circular(25),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(25),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: color),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Secondary action: a small icon with its name.
class ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool busy;

  /// Set on backgrounds that do not follow the theme.
  final Color? foreground;
  final VoidCallback onTap;

  const ActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.busy = false,
    this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final base = foreground ?? p.textPrimary;
    final color = active ? p.accent : base;
    return Semantics(
      button: true,
      child: Material(
        color: active
            ? p.accent.withValues(alpha: 0.16)
            : base.withValues(
                alpha: p.isDark || foreground != null ? 0.12 : 0.05,
              ),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: busy
                      ? CircularProgressIndicator(strokeWidth: 2, color: color)
                      : Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  // The ellipsis in some labels comes from a taller font.
                  strutStyle: const StrutStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    forceStrutHeight: true,
                  ),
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
}
