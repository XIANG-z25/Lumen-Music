import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/player_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../../theme/phone_text_scale.dart';
import 'album_art.dart';
import 'platform_badge.dart';
import 'song_context_menu.dart';
import 'song_labels.dart';

/// Bold section title. With [onTap] it ends in a chevron and opens more.
class ShelfHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  const ShelfHeader({super.key, required this.title, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: responsiveHorizontalPadding(context),
      ),
      child: Row(
        children: [
          Flexible(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (onTap != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 4, top: 2),
                        child: Icon(
                          CupertinoIcons.chevron_right,
                          size: 16,
                          color: p.textTertiary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// Small button at the end of a [ShelfHeader].
class ShelfAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const ShelfAction({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        visualDensity: VisualDensity.compact,
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Keeps the height of a shelf while it loads and offers a retry when it
/// fails. An empty shelf disappears together with its header.
class AsyncShelf<T> extends StatelessWidget {
  final AsyncValue<List<T>> value;
  final Widget header;
  final double height;
  final VoidCallback onRetry;
  final Widget Function(List<T> items) builder;

  const AsyncShelf({
    super.key,
    required this.value,
    required this.header,
    required this.height,
    required this.onRetry,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = value.value;
    final Widget body;
    if (items != null) {
      if (items.isEmpty) return const SizedBox.shrink();
      body = builder(items);
    } else if (value.hasError) {
      body = SizedBox(
        height: 72,
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: Icon(CupertinoIcons.refresh, size: 15, color: p.accent),
            label: Text('没有加载出来，点按重试', style: TextStyle(color: p.accent)),
          ),
        ),
      );
    } else {
      body = SizedBox(
        height: height,
        child: const Center(child: CupertinoActivityIndicator(radius: 11)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, const SizedBox(height: 4), body],
      ),
    );
  }
}

/// Text below a cover grows with the system font size, so shelves must too.
double shelfTextScale(BuildContext context) =>
    math.max(1, textScaleOf(context));

double shelfCardWidth(BuildContext context) => responsiveHorizontalCardWidth(
      MediaQuery.sizeOf(context).width,
      isMobile: true,
      desktopWidth: 172,
      leftInset: responsiveHorizontalPadding(context),
      mobileSpacing: 12,
    );

/// Height of a [CardShelf] whose cards have [textLines] lines below the cover.
double cardShelfHeight(BuildContext context, {int textLines = 3}) =>
    shelfCardWidth(context) + 12 + 18 * textLines * shelfTextScale(context);

/// One row of cards that scrolls sideways.
class CardShelf extends StatelessWidget {
  /// Unique on its page. Without it the row would share the remembered scroll
  /// position of the page around it.
  final String storageId;
  final int itemCount;
  final double height;
  final double cardWidth;
  final Widget Function(BuildContext context, int index) itemBuilder;

  const CardShelf({
    super.key,
    required this.storageId,
    required this.itemCount,
    required this.height,
    required this.cardWidth,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        key: PageStorageKey<String>('shelf-$storageId'),
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: responsiveHorizontalPadding(context),
        ),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: cardWidth, child: itemBuilder(context, index)),
        ),
      ),
    );
  }
}

/// Songs in columns of [rows] that snap sideways, page by page.
class SongPager extends StatefulWidget {
  static const int rows = 4;

  static double rowExtent(BuildContext context) =>
      scaledExtent(context, 64, text: 42);

  static double height(BuildContext context) => rows * rowExtent(context);

  /// See [CardShelf.storageId].
  final String storageId;
  final List<SongItem> songs;
  final int maxSongs;

  /// Played from the tapped song on. Songs beyond [maxSongs] are included.
  final void Function(int index) onPlay;

  const SongPager({
    super.key,
    required this.storageId,
    required this.songs,
    required this.onPlay,
    this.maxSongs = 24,
  });

  @override
  State<SongPager> createState() => _SongPagerState();
}

class _SongPagerState extends State<SongPager> {
  PageController? _controller;
  double _fraction = 0;

  @override
  void didUpdateWidget(SongPager old) {
    super.didUpdateWidget(old);
    if (!identical(old.songs, widget.songs) &&
        (_controller?.hasClients ?? false)) {
      _controller!.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = responsiveHorizontalPadding(context);
    final perScreen = math.max(1, (width / 380).floor());
    // Lets the next column show a little, so it is clear that there is more.
    final fraction = (width - hPad * 1.6) / width / perScreen;
    if (fraction != _fraction) {
      _fraction = fraction;
      _controller?.dispose();
      _controller = PageController(viewportFraction: fraction);
    }
    final count = math.min(widget.songs.length, widget.maxSongs);
    final pages = (count / SongPager.rows).ceil();
    return SizedBox(
      height: math.min(count, SongPager.rows) * SongPager.rowExtent(context),
      child: PageView.builder(
        key: PageStorageKey<String>('songs-${widget.storageId}'),
        controller: _controller,
        padEnds: false,
        itemCount: pages,
        itemBuilder: (context, page) {
          final start = page * SongPager.rows;
          final end = math.min(start + SongPager.rows, count);
          return Padding(
            padding: EdgeInsets.only(left: hPad),
            child: Column(
              children: [
                for (var i = start; i < end; i++)
                  SongTile(
                    song: widget.songs[i],
                    onTap: () => widget.onPlay(i),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SongTile extends ConsumerWidget {
  final SongItem song;
  final VoidCallback onTap;

  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final isCurrent = ref.watch(
      playerProvider.select((s) => s.currentSong?.uniqueKey == song.uniqueKey),
    );
    void openMenu() => showSongContextMenu(
          context: context,
          ref: ref,
          globalPosition: Offset.zero,
          song: song,
        );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: openMenu,
      child: SizedBox(
        height: SongPager.rowExtent(context),
        child: Row(
          children: [
            NowPlayingArt(url: song.coverUrl, size: 50, isCurrent: isCurrent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SongTitle(song: song, isCurrent: isCurrent, fontSize: 15.5),
                  const SizedBox(height: 4),
                  SongDetails(song: song, showAlbum: false),
                ],
              ),
            ),
            if (PlatformBadgeScope.shows(context, song.platform))
              PlatformBadge(platform: song.platform, compact: true),
            Semantics(
              button: true,
              label: '更多操作',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openMenu,
                child: SizedBox(
                  width: 40,
                  height: double.infinity,
                  child: Icon(
                    CupertinoIcons.ellipsis_vertical,
                    size: 17,
                    color: p.textTertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
