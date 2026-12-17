import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/system/app_visibility.dart';
import 'album_art.dart';

/// A record with the cover as its label, turning while the music plays, and an
/// arm that swings onto it.
class VinylRecord extends StatefulWidget {
  final String url;
  final bool isPlaying;

  /// Diameter of the record with the ring around it.
  final double size;

  const VinylRecord({
    super.key,
    required this.url,
    required this.isPlaying,
    required this.size,
  });

  /// Height of record and arm, as a multiple of the diameter.
  static const double aspect = 1.2;

  @override
  State<VinylRecord> createState() => _VinylRecordState();
}

class _VinylRecordState extends State<VinylRecord> {
  /// A full turn takes this long. Slow enough for a third of the frames of a
  /// 120 Hz display to look smooth, which spares the battery the others.
  static const Duration _turn = Duration(seconds: 24);
  static const Duration _tick = Duration(milliseconds: 25);

  final ValueNotifier<double> _turns = ValueNotifier(0);
  final Stopwatch _watch = Stopwatch();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    AppVisibility.instance.visible.addListener(_update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(VinylRecord old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _update() {
    final turning = widget.isPlaying &&
        AppVisibility.instance.visible.value &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (turning == (_timer != null)) return;
    if (turning) {
      _watch.start();
      _timer = Timer.periodic(
        _tick,
        (_) => _turns.value =
            _watch.elapsedMicroseconds / _turn.inMicroseconds % 1,
      );
    } else {
      _watch.stop();
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    AppVisibility.instance.visible.removeListener(_update);
    _timer?.cancel();
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final label = size * 0.63;
    return SizedBox(
      width: size,
      height: size * VinylRecord.aspect,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _DiscPainter()),
                  ),
                ),
                RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _turns,
                    builder: (context, turns, child) => Transform.rotate(
                      angle: turns * 2 * math.pi,
                      child: child,
                    ),
                    child: AlbumArt(
                      url: widget.url,
                      size: label,
                      borderRadius: label / 2,
                      gapless: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Turns around the pivot at the top.
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedRotation(
                  turns: widget.isPlaying ? 0 : -25 / 360,
                  alignment: const Alignment(0, -0.92),
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeInOutCubic,
                  child: const CustomPaint(painter: _ArmPainter()),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    final radius = outer * 0.92;
    canvas
      ..drawCircle(center, outer, Paint()..color = const Color(0x14FFFFFF))
      ..drawCircle(
        center,
        outer - 0.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x1FFFFFFF),
      )
      ..drawCircle(center, radius, Paint()..color = const Color(0xFF0E0E10))
      // Light falling onto the grooves from two sides.
      ..drawCircle(
        center,
        radius,
        Paint()
          ..shader = const SweepGradient(
            colors: [
              Color(0x00FFFFFF),
              Color(0x24FFFFFF),
              Color(0x00FFFFFF),
              Color(0x00FFFFFF),
              Color(0x24FFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: [0.02, 0.12, 0.24, 0.52, 0.62, 0.74],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = const Color(0x0FFFFFFF);
    for (var r = radius * 0.72; r < radius * 0.98; r += 3.5) {
      canvas.drawCircle(center, r, groove);
    }
  }

  @override
  bool shouldRepaint(_DiscPainter old) => false;
}

class _ArmPainter extends CustomPainter {
  const _ArmPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width;
    final pivot = Offset(size.width / 2, size.height * 0.04);
    final bend = pivot + Offset(unit * 0.075, unit * 0.265);
    final end = pivot + Offset(unit * 0.215, unit * 0.375);
    final arm = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.017
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFF1F0F3);
    canvas
      ..drawCircle(
        pivot,
        unit * 0.044,
        Paint()..color = const Color(0x33FFFFFF),
      )
      ..drawPath(
        Path()
          ..moveTo(pivot.dx, pivot.dy)
          ..lineTo(bend.dx - unit * 0.008, bend.dy - unit * 0.03)
          ..quadraticBezierTo(
            bend.dx,
            bend.dy,
            bend.dx + unit * 0.026,
            bend.dy + unit * 0.02,
          )
          ..lineTo(end.dx, end.dy),
        arm,
      )
      ..drawCircle(
        pivot,
        unit * 0.027,
        Paint()..color = const Color(0xFFF1F0F3),
      )
      ..drawCircle(
        pivot,
        unit * 0.010,
        Paint()..color = const Color(0xFFC9C8CE),
      )
      ..save()
      ..translate(end.dx, end.dy)
      ..rotate((end - bend).direction)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            -unit * 0.01,
            -unit * 0.023,
            unit * 0.085,
            unit * 0.046,
          ),
          Radius.circular(unit * 0.010),
        ),
        Paint()..color = const Color(0xFFF1F0F3),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            unit * 0.052,
            -unit * 0.029,
            unit * 0.034,
            unit * 0.058,
          ),
          Radius.circular(unit * 0.008),
        ),
        Paint()..color = const Color(0xFFFFFFFF),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ArmPainter old) => false;
}
