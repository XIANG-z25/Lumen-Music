import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../models/music_models.dart';

/// Shows a song and lets the neighbours in the queue be swiped in.
class SongSwiper extends StatefulWidget {
  final SongItem song;

  /// Place of [song] in the queue, which can have a song more than once.
  final int index;
  final SongItem? previous;
  final SongItem? next;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final Widget Function(SongItem song, {required bool isCurrent}) builder;

  const SongSwiper({
    super.key,
    required this.song,
    required this.index,
    required this.previous,
    required this.next,
    required this.onPrevious,
    required this.onNext,
    required this.builder,
  });

  @override
  State<SongSwiper> createState() => _SongSwiperState();
}

class _SongSwiperState extends State<SongSwiper>
    with SingleTickerProviderStateMixin {
  /// How far the song is moved, in widths. Negative is towards the next one.
  late final AnimationController _offset =
      AnimationController.unbounded(vsync: this);

  /// Runs from the end of a swipe until the player has changed the song.
  Timer? _waiting;

  @override
  void didUpdateWidget(SongSwiper old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index ||
        old.song.uniqueKey != widget.song.uniqueKey) {
      _waiting?.cancel();
      _waiting = null;
      _offset.value = 0;
    }
  }

  @override
  void dispose() {
    _waiting?.cancel();
    _offset.dispose();
    super.dispose();
  }

  void _return() => _offset.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );

  void _onUpdate(DragUpdateDetails details, double width) {
    if (_waiting != null) return;
    final neighbour = _offset.value < 0 ? widget.next : widget.previous;
    // Pulls back where there is nothing to swipe to.
    final weight = neighbour == null ? 0.3 : 1.0;
    _offset.value = (_offset.value + details.primaryDelta! / width * weight)
        .clamp(-1.0, 1.0);
  }

  Future<void> _onEnd(DragEndDetails details) async {
    if (_waiting != null) return;
    final velocity = details.primaryVelocity ?? 0;
    final offset = _offset.value;
    final isFar = offset.abs() > 0.2;
    final toNext = offset < 0 && velocity < 280 && (isFar || velocity < -280);
    final toPrevious =
        offset > 0 && velocity > -280 && (isFar || velocity > 280);
    if (!(toNext && widget.next != null) &&
        !(toPrevious && widget.previous != null)) {
      _return();
      return;
    }
    await _offset
        .animateTo(
          toNext ? -1 : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        )
        .orCancel
        .catchError((_) {});
    if (!mounted || _offset.value.abs() != 1) return;
    _waiting = Timer(const Duration(milliseconds: 700), () {
      _waiting = null;
      if (mounted) _return();
    });
    toNext ? widget.onNext() : widget.onPrevious();
  }

  @override
  Widget build(BuildContext context) {
    final previous = widget.previous;
    final next = widget.next;
    final current = widget.builder(widget.song, isCurrent: true);
    return Semantics(
      customSemanticsActions: {
        if (next != null)
          const CustomSemanticsAction(label: '下一首'): widget.onNext,
        if (previous != null)
          const CustomSemanticsAction(label: '上一首'): widget.onPrevious,
      },
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) => _onUpdate(details, width),
            onHorizontalDragEnd: _onEnd,
            onHorizontalDragCancel: () {
              if (_waiting == null && _offset.value != 0) _return();
            },
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _offset,
                child: current,
                builder: (context, child) {
                  final offset = _offset.value;
                  final neighbour = offset < 0 ? next : previous;
                  return Stack(
                    children: [
                      _moved(child!, offset, width),
                      if (offset != 0 && neighbour != null)
                        Positioned.fill(
                          child: ExcludeSemantics(
                            child: _moved(
                              widget.builder(neighbour, isCurrent: false),
                              offset + (offset < 0 ? 1 : -1),
                              width,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _moved(Widget child, double offset, double width) =>
      Transform.translate(
        offset: Offset(offset * width, 0),
        child: Opacity(
          opacity: (1 - offset.abs() * 1.15).clamp(0.0, 1.0),
          child: child,
        ),
      );
}
