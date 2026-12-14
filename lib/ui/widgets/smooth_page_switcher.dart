import 'package:flutter/material.dart';

import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';

/// Shared page-transition container providing opaque tab crossfades and
/// directional iOS-style push/pop transitions without transparent overlap flashes.
class SmoothPageSwitcher extends StatefulWidget {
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
  State<SmoothPageSwitcher> createState() => _SmoothPageSwitcherState();
}

class _SmoothPageSwitcherState extends State<SmoothPageSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Widget _currentChild;
  late ValueKey<String> _currentKey;
  Widget? _previousChild;
  ValueKey<String>? _previousKey;
  NavTransition _activeTransition = NavTransition.tab;

  @override
  void initState() {
    super.initState();
    _currentKey = widget.pageKey;
    _currentChild = KeyedSubtree(key: widget.pageKey, child: widget.child);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _previousChild = null;
            _previousKey = null;
          });
        }
      });
  }

  @override
  void didUpdateWidget(covariant SmoothPageSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pageKey != _currentKey) {
      _previousChild = _currentChild;
      _previousKey = _currentKey;
      _currentKey = widget.pageKey;
      _currentChild = KeyedSubtree(key: widget.pageKey, child: widget.child);
      _activeTransition = widget.transition;
      _controller.duration = widget.transition == NavTransition.tab
          ? const Duration(milliseconds: 150)
          : const Duration(milliseconds: 240);
      _controller.forward(from: 0.0);
    } else {
      _currentChild = KeyedSubtree(key: widget.pageKey, child: widget.child);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _opaquePage(ThemePalette p, Widget child) {
    return RepaintBoundary(
      child: Material(
        type: MaterialType.canvas,
        color: p.windowBg,
        child: child,
      ),
    );
  }

  Widget _buildPageSlot(
    ThemePalette p, {
    required ValueKey<String> pageKey,
    required Widget pageChild,
    Offset translation = Offset.zero,
    double opacity = 1.0,
    List<BoxShadow> boxShadow = const [],
    double foregroundDim = 0.0,
    bool ignoringPointer = false,
  }) {
    return FractionalTranslation(
      key: ValueKey('slot-${pageKey.value}'),
      translation: translation,
      child: Opacity(
        opacity: opacity,
        child: IgnorePointer(
          ignoring: ignoringPointer,
          child: DecoratedBox(
            decoration: boxShadow.isEmpty
                ? const BoxDecoration()
                : BoxDecoration(boxShadow: boxShadow),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _opaquePage(p, pageChild),
                if (foregroundDim > 0)
                  IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: foregroundDim),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final isTransitioning =
              _previousChild != null && _controller.status != AnimationStatus.completed;
          if (!isTransitioning) {
            return Stack(
              fit: StackFit.expand,
              children: [
                _buildPageSlot(
                  p,
                  pageKey: _currentKey,
                  pageChild: _currentChild,
                ),
              ],
            );
          }

          final curved = Curves.easeOutCubic.transform(_controller.value);
          final prevKey = _previousKey ?? _currentKey;

          if (_activeTransition == NavTransition.tab) {
            return Stack(
              fit: StackFit.expand,
              children: [
                _buildPageSlot(
                  p,
                  pageKey: prevKey,
                  pageChild: _previousChild!,
                  ignoringPointer: true,
                ),
                _buildPageSlot(
                  p,
                  pageKey: _currentKey,
                  pageChild: _currentChild,
                  opacity: curved,
                ),
              ],
            );
          }

          if (_activeTransition == NavTransition.push) {
            return Stack(
              fit: StackFit.expand,
              children: [
                _buildPageSlot(
                  p,
                  pageKey: prevKey,
                  pageChild: _previousChild!,
                  translation: Offset(-0.24 * curved, 0),
                  foregroundDim: 0.14 * curved,
                  ignoringPointer: true,
                ),
                _buildPageSlot(
                  p,
                  pageKey: _currentKey,
                  pageChild: _currentChild,
                  translation: Offset(1.0 - curved, 0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18 * (1.0 - curved)),
                      blurRadius: 16,
                      offset: const Offset(-6, 0),
                    ),
                  ],
                ),
              ],
            );
          }

          // NavTransition.pop: opaque outgoing page slides completely off to the right ON TOP of incoming
          return Stack(
            fit: StackFit.expand,
            children: [
              _buildPageSlot(
                p,
                pageKey: _currentKey,
                pageChild: _currentChild,
                translation: Offset(-0.24 * (1.0 - curved), 0),
                foregroundDim: 0.14 * (1.0 - curved),
              ),
              _buildPageSlot(
                p,
                pageKey: prevKey,
                pageChild: _previousChild!,
                translation: Offset(curved, 0),
                ignoringPointer: true,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18 * (1.0 - curved)),
                    blurRadius: 16,
                    offset: const Offset(-6, 0),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
