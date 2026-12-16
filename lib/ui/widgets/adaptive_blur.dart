import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/settings_provider.dart';

/// Frosted backdrop that keeps full GPU blur on Desktop and automatically
/// degrades to tinted translucency on Android when system battery saver /
/// `disableAnimations` is active or when the user enables Low-Power Blur.
///
/// Set [persistent] for chrome that stays on top of scrolling content (mini
/// player, tab bar). A live blur there has to be recomputed on every scrolled
/// frame, which alone can exceed the 8.3 ms budget of a 120 Hz panel, so on
/// Android those surfaces always use the (nearly opaque) tint instead.
class AdaptiveFrostedBlur extends ConsumerWidget {
  final double sigma;
  final Color fallbackColor;
  final Widget child;
  final double androidMaxSigma;
  final bool persistent;

  const AdaptiveFrostedBlur({
    super.key,
    required this.sigma,
    required this.fallbackColor,
    required this.child,
    this.androidMaxSigma = 24,
    this.persistent = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Platform.isAndroid) {
      return ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: child,
        ),
      );
    }

    if (persistent) {
      return ColoredBox(color: fallbackColor, child: child);
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final userLowPower = ref.watch(
      settingsProvider.select((s) => s.androidLowPowerBlur),
    );
    if (reduceMotion || userLowPower) {
      return ColoredBox(
        color: fallbackColor,
        child: child,
      );
    }

    final effectiveSigma = sigma.clamp(0.0, androidMaxSigma).toDouble();
    return RepaintBoundary(
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: effectiveSigma,
            sigmaY: effectiveSigma,
          ),
          child: child,
        ),
      ),
    );
  }
}
