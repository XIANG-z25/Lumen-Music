import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'album_art.dart';

/// The colour a cover is remembered by, in tones that suit a background.
@immutable
class CoverTint {
  final double hue;
  final double saturation;

  const CoverTint(this.hue, this.saturation);

  factory CoverTint.of(Color color) {
    final hsl = HSLColor.fromColor(color);
    return CoverTint(hsl.hue, hsl.saturation);
  }

  Color _tone(double maxSaturation, double lightness) => HSLColor.fromAHSL(
        1,
        hue,
        math.min(saturation, maxSaturation),
        lightness,
      ).toColor();

  /// Behind white text.
  Color get deep => _tone(0.52, 0.29);

  /// Top of a page, below the theme's own text colours.
  Color backdrop({required bool dark}) =>
      dark ? _tone(0.58, 0.27) : _tone(0.62, 0.84);

  /// Finds the most prominent vivid hue in [rgba], a list of 8-bit pixels.
  static CoverTint fromPixels(Uint8List rgba) {
    const bins = 18;
    final weight = List<double>.filled(bins, 0);
    final x = List<double>.filled(bins, 0);
    final y = List<double>.filled(bins, 0);
    final saturation = List<double>.filled(bins, 0);
    var samples = 0;
    // Every seventh pixel is plenty, and does not line up with the rows.
    for (var i = 0; i + 3 < rgba.length; i += 4 * 7) {
      samples++;
      final r = rgba[i] / 255, g = rgba[i + 1] / 255, b = rgba[i + 2] / 255;
      final high = math.max(r, math.max(g, b));
      final low = math.min(r, math.min(g, b));
      final chroma = high - low;
      if (chroma < 0.06) continue;
      final hue = switch (high) {
            _ when high == r => ((g - b) / chroma) % 6,
            _ when high == g => (b - r) / chroma + 2,
            _ => (r - g) / chroma + 4,
          } *
          60;
      final lightness = (high + low) / 2;
      final s = chroma / (1 - (2 * lightness - 1).abs()).clamp(0.05, 1.0);
      // [chroma] alone favours vivid midtones over nearly black or white ones.
      final w = chroma * chroma;
      final bin = (hue / 360 * bins).floor() % bins;
      final angle = hue * math.pi / 180;
      weight[bin] += w;
      x[bin] += w * math.cos(angle);
      y[bin] += w * math.sin(angle);
      saturation[bin] += w * s.clamp(0.0, 1.0);
    }
    var best = 0;
    var bestWeight = 0.0;
    for (var i = 0; i < bins; i++) {
      final around =
          weight[i] + (weight[(i + 1) % bins] + weight[(i - 1) % bins]) / 2;
      if (around > bestWeight) {
        best = i;
        bestWeight = around;
      }
    }
    // Black-and-white covers get a cool grey instead of a random hue.
    if (samples == 0 || weight[best] == 0 || bestWeight / samples < 0.004) {
      return const CoverTint(250, 0.07);
    }
    final hue = math.atan2(y[best], x[best]) * 180 / math.pi;
    return CoverTint(hue % 360, saturation[best] / weight[best]);
  }

  @override
  bool operator ==(Object other) =>
      other is CoverTint &&
      other.hue == hue &&
      other.saturation == saturation;

  @override
  int get hashCode => Object.hash(hue, saturation);
}

/// Tint of the cover at a URL, or `null` when there is none to look at. Every
/// cover is looked at once; the result is kept for as long as the app runs.
final coverTintProvider = FutureProvider.family<CoverTint?, String>(
  (ref, url) async {
    final resolved = NeteaseNetworkImage.resolveArtworkUrl(url, targetPx: 120);
    if (resolved.primary.isEmpty) return null;
    final image = await _load(
      NeteaseNetworkImage(
        resolved.primary,
        fallbackUrl: resolved.fallback,
        decodePx: 120,
      ),
    );
    if (image == null) return null;
    try {
      final data = await image.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return data == null
          ? null
          : CoverTint.fromPixels(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  },
  retry: (_, _) => null,
);

Future<ImageInfo?> _load(ImageProvider provider) {
  final done = Completer<ImageInfo?>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish(ImageInfo? info) {
    stream.removeListener(listener);
    if (done.isCompleted) {
      info?.dispose();
    } else {
      done.complete(info);
    }
  }

  listener = ImageStreamListener(
    (info, _) => finish(info),
    onError: (_, _) => finish(null),
  );
  stream.addListener(listener);
  return done.future;
}
