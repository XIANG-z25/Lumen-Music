import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/apple_music_theme.dart';
import 'cover_tint.dart';

/// Background of a page on phones: a soft glow in the theme colour, or, below
/// a [BackdropCover], in the colour of that cover.
///
/// The glow is a fixed gradient that only repaints when its colour changes, so
/// scrolling above it costs nothing extra.
class PageBackdrop extends ConsumerStatefulWidget {
  final Widget child;

  const PageBackdrop({super.key, required this.child});

  @override
  ConsumerState<PageBackdrop> createState() => _PageBackdropState();
}

class _PageBackdropState extends ConsumerState<PageBackdrop> {
  String? _coverUrl;

  void _setCover(String? url) {
    if (_coverUrl == url) return;
    // Called while the page below is being built.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && _coverUrl != url) setState(() => _coverUrl = url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final url = _coverUrl;
    final tint =
        url == null ? null : ref.watch(coverTintProvider(url)).value;
    return _BackdropScope(
      setCover: _setCover,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                end: tint?.backdrop(dark: p.isDark) ??
                    p.accent.withValues(alpha: 0),
              ),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, color, _) => CustomPaint(
                painter: _GlowPainter(palette: p, cover: color!),
              ),
            ),
          ),
          SafeArea(bottom: false, child: widget.child),
        ],
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  final ThemePalette palette;

  /// Transparent while there is no cover.
  final Color cover;

  _GlowPainter({required this.palette, required this.cover});

  @override
  void paint(Canvas canvas, Size size) {
    final coverShare = cover.a;
    if (coverShare > 0) {
      final rect = Rect.fromLTWH(0, 0, size.width, size.height * 0.72);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              cover,
              cover.withValues(alpha: 0.62 * coverShare),
              cover.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(rect),
      );
    }
    final themeShare = 1 - coverShare;
    if (themeShare <= 0) return;
    final rect = Rect.fromLTWH(0, 0, size.width, 440);
    void glow(Color color, Alignment center, double alpha) => canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: center,
              radius: 1.05,
              colors: [
                color.withValues(alpha: alpha * themeShare),
                color.withValues(alpha: alpha * themeShare * 0.35),
                color.withValues(alpha: 0),
              ],
              stops: const [0, 0.5, 1],
            ).createShader(rect),
        );
    final strength = palette.isDark ? 0.30 : 0.20;
    glow(palette.accent, const Alignment(-0.85, -1.15), strength);
    glow(palette.accentShift, const Alignment(0.95, -1.2), strength * 0.75);
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.cover != cover ||
      old.palette.accent != palette.accent ||
      old.palette.isDark != palette.isDark;
}

class _BackdropScope extends InheritedWidget {
  final ValueChanged<String?> setCover;

  const _BackdropScope({required this.setCover, required super.child});

  @override
  bool updateShouldNotify(_BackdropScope old) => false;
}

/// Colours the [PageBackdrop] around it like the cover at [url]. Does nothing
/// where there is no such backdrop, as on desktops.
class BackdropCover extends StatefulWidget {
  final String url;
  final Widget child;

  const BackdropCover({super.key, required this.url, required this.child});

  @override
  State<BackdropCover> createState() => _BackdropCoverState();
}

class _BackdropCoverState extends State<BackdropCover> {
  void _apply() => context
      .getInheritedWidgetOfExactType<_BackdropScope>()
      ?.setCover(widget.url.isEmpty ? null : widget.url);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didUpdateWidget(BackdropCover old) {
    super.didUpdateWidget(old);
    _apply();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
