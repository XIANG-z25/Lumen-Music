import 'package:flutter/material.dart';

import '../../providers/navigation_provider.dart';

/// Shared page-transition container providing smooth tab crossfades and
/// directional iOS-style push/pop transitions across desktop and mobile shells.
class SmoothPageSwitcher extends StatelessWidget {
  final ValueKey<String> pageKey;
  final NavTransition transition;
  final Widget child;

  const SmoothPageSwitcher({
    super.key,
    required this.pageKey,
    required this.transition,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final duration = transition == NavTransition.tab
        ? const Duration(milliseconds: 220)
        : const Duration(milliseconds: 280);

    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          fit: StackFit.expand,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == pageKey;
        final Widget animatedChild;
        if (transition == NavTransition.tab) {
          final dy = isIncoming ? 0.02 : -0.012;
          final offset = Tween<Offset>(
            begin: Offset(0, dy),
            end: Offset.zero,
          ).animate(animation);
          animatedChild = FadeTransition(
            opacity: animation,
            child: SlideTransition(position: offset, child: child),
          );
        } else {
          final isPush = transition == NavTransition.push;
          final beginDx = isPush
              ? (isIncoming ? 0.24 : -0.08)
              : (isIncoming ? -0.10 : 0.26);
          final offset = Tween<Offset>(
            begin: Offset(beginDx, 0),
            end: Offset.zero,
          ).animate(animation);
          animatedChild = FadeTransition(
            opacity: animation,
            child: SlideTransition(position: offset, child: child),
          );
        }
        return IgnorePointer(
          ignoring: !isIncoming,
          child: animatedChild,
        );
      },
      child: KeyedSubtree(key: pageKey, child: child),
    );
  }
}
