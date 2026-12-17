import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/recommend/music_taste.dart';

/// What stands for a taste on its tile: a character of the language or a
/// symbol of the style.
extension on MusicTaste {
  String? get glyph => switch (this) {
        MusicTaste.mandarin => '华',
        MusicTaste.western => 'A',
        MusicTaste.japanese => 'あ',
        MusicTaste.korean => '한',
        MusicTaste.cantonese => '粤',
        _ => null,
      };

  IconData? get icon => switch (this) {
        MusicTaste.hiphop => CupertinoIcons.mic_fill,
        MusicTaste.electronic => CupertinoIcons.waveform,
        MusicTaste.rnb => CupertinoIcons.moon_stars_fill,
        MusicTaste.rock => CupertinoIcons.guitars,
        MusicTaste.folk => CupertinoIcons.tree,
        MusicTaste.jazz => CupertinoIcons.music_mic,
        MusicTaste.classical => CupertinoIcons.music_note_2,
        MusicTaste.anime => CupertinoIcons.sparkles,
        MusicTaste.soundtrack => CupertinoIcons.film_fill,
        MusicTaste.instrumental => CupertinoIcons.wind,
        _ => null,
      };
}

/// Gradient in the colour of [taste], darker where the white text goes.
LinearGradient tasteGradient(MusicTaste taste) {
  final hsl = HSLColor.fromColor(taste.color);
  return LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [
      hsl
          .withHue((hsl.hue + 26) % 360)
          .withLightness((hsl.lightness + 0.08).clamp(0.0, 0.7))
          .toColor(),
      hsl.withLightness((hsl.lightness - 0.07).clamp(0.2, 0.6)).toColor(),
    ],
  );
}

class TasteTile extends StatelessWidget {
  final MusicTaste taste;
  final double width;
  final double height;
  final VoidCallback onTap;

  const TasteTile({
    super.key,
    required this.taste,
    required this.width,
    required this.height,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const faint = Color(0x66FFFFFF);
    final glyph = taste.glyph;
    return Semantics(
      button: true,
      label: taste.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: width,
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: tasteGradient(taste)),
              child: CustomPaint(
                painter: const _RipplePainter(),
                child: Stack(
                  children: [
                    Positioned(
                      right: 10,
                      top: 8,
                      child: glyph == null
                          ? Icon(taste.icon, size: 26, color: faint)
                          : Text(
                              glyph,
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                fontSize: 25,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                color: faint,
                              ),
                            ),
                    ),
                    Positioned(
                      left: 13,
                      right: 8,
                      bottom: 11,
                      child: Text(
                        taste.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rings spreading from the corner, like the grooves of a record.
class _RipplePainter extends CustomPainter {
  const _RipplePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.9, size.height * 0.28);
    final paint = Paint()..color = const Color(0x12FFFFFF);
    for (final radius in const [0.42, 0.72, 1.04]) {
      canvas.drawCircle(center, size.height * radius, paint);
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => false;
}
