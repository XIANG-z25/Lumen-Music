import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'apple_music_theme.dart';

/// Enlarges all text on phones, on top of the font size set in the system.
class PhoneTextScale extends StatelessWidget {
  final Widget child;

  const PhoneTextScale({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: isMobileUi(context)
          ? media.copyWith(textScaler: _PhoneTextScaler(media.textScaler))
          : media,
      child: child,
    );
  }
}

/// How much larger than written in the code text is. Heights of rows, which
/// have to be known without laying text out, go by this.
double textScaleOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) / 14;

/// [height] at normal text size, of which [text] is taken up by text.
double scaledExtent(
  BuildContext context,
  double height, {
  required double text,
}) {
  final growth = textScaleOf(context) - 1;
  return growth <= 0 ? height : height + text * growth;
}

class _PhoneTextScaler extends TextScaler {
  static const double _base = 1.1;

  /// Beyond this a line holds too few characters for names of songs.
  static const double _max = 1.5;

  final TextScaler system;

  /// Kept from when this was made: [system] always answers with the current
  /// size, which would make an old and a new scaler look the same.
  @override
  final double textScaleFactor;

  _PhoneTextScaler(TextScaler system)
      : system = system.clamp(maxScaleFactor: _max),
        textScaleFactor = math.min(system.textScaleFactor, _max) * _base;

  @override
  double scale(double fontSize) => system.scale(fontSize * _base);

  @override
  bool operator ==(Object other) =>
      other is _PhoneTextScaler && other.textScaleFactor == textScaleFactor;

  @override
  int get hashCode => textScaleFactor.hashCode;
}

/// Large title at the top of a page. It is big as it is, so it grows less and
/// leaves room for what is next to it.
class PageTitle extends StatelessWidget {
  final String text;

  const PageTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textScaler:
          MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
      style: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: context.palette.textPrimary,
      ),
    );
  }
}
