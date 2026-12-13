import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/playlist_card.dart';
import '../widgets/song_context_menu.dart';
import '../widgets/song_row.dart';

class SearchPage extends ConsumerStatefulWidget {
  final String query;

  const SearchPage({super.key, required this.query});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller;
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
    if (ref.read(navigationProvider).searchFocusRequested) {
      _focusSearchInput();
    }
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && _controller.text != widget.query) {
      _controller.text = widget.query;
    }
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _focusSearchInput() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      if (_controller.text.isNotEmpty) {
        _controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _controller.text.length,
        );
      }
      ref.read(navigationProvider.notifier).consumeSearchFocus();
    });
  }

  void _submit(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    ref.read(navigationProvider.notifier).openSearch(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final bottomPad = isMobile ? 136.0 : 48.0;

    ref.listen<int>(
      navigationProvider.select((s) => s.searchFocusSeq),
      (prev, next) {
        if (next != prev &&
            ref.read(navigationProvider).searchFocusRequested) {
          _focusSearchInput();
        }
      },
    );

    if (widget.query.trim().isEmpty) {
      if (!isMobile) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.search,
                size: 48,
                color: p.textTertiary,
              ),
              const SizedBox(height: 12),
              Text(
                '在左侧搜索框输入歌曲、歌手或歌单',
                style: TextStyle(
                  fontSize: 15,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        );
      }

      const quickTags = ['周杰伦', '日语', '林俊杰', '纯音乐', 'City Pop', 'Lo-Fi'];
      return ListView(
        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, bottomPad),
        children: [
          Text(
            '搜索',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          _MobileSearchBar(
            controller: _controller,
            focusNode: _searchFocusNode,
            onSubmit: _submit,
          ),
          const SizedBox(height: 24),
          Text(
            '热门搜索',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final tag in quickTags)
                ActionChip(
                  label: Text(tag),
                  labelStyle: TextStyle(fontSize: 13, color: p.textPrimary),
                  backgroundColor: p.surfaceCard,
                  side: BorderSide(color: p.divider),
                  onPressed: () {
                    _controller.text = tag;
                    _submit(tag);
                  },
                ),
            ],
          ),
        ],
      );
    }

    final asyncResults = ref.watch(searchResultsProvider(widget.query));
    final currentSongId = ref.watch(playerProvider.select((s) => s.currentSong?.id));
    final authState = ref.watch(authProvider);
    final localMusic = ref.watch(localMusicProvider);

    return asyncResults.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Text(
          '搜索失败: $err',
          style: TextStyle(color: p.textSecondary),
        ),
      ),
      data: (results) => ListView(
        padding: EdgeInsets.fromLTRB(
          hPad,
          isMobile ? 16 : 24,
          hPad,
          bottomPad,
        ),
        children: [
          if (isMobile) ...[
            _MobileSearchBar(
              controller: _controller,
              focusNode: _searchFocusNode,
              onSubmit: _submit,
              onClear: () {
                _controller.clear();
                ref
                    .read(navigationProvider.notifier)
                    .goToSection(AppSection.search);
              },
            ),
            const SizedBox(height: 16),
          ],
          Text(
            '搜索「${widget.query}」',
            style: TextStyle(
              fontSize: isMobile ? 24 : 28,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Divider(color: p.divider, height: 1),
          if (results.artists.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              '艺人',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: isMobile ? 124 : 146,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: results.artists.length,
                separatorBuilder: (_, _) =>
                    SizedBox(width: isMobile ? 12 : 18),
                itemBuilder: (context, index) {
                  final artist = results.artists[index];
                  return _SearchArtistCard(
                    artist: artist,
                    avatarSize: isMobile ? 76 : 96,
                    onTap: () => ref
                        .read(navigationProvider.notifier)
                        .openArtist(artist.id, title: artist.name),
                  );
                },
              ),
            ),
          ],
          if (results.albums.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              '专辑',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale =
                    MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4);
                final cardWidth = responsiveHorizontalCardWidth(
                  constraints.maxWidth,
                  isMobile: isMobile,
                  desktopWidth: 160,
                  leftInset: 0,
                  mobileSpacing: 10,
                );
                final shelfHeight =
                    isMobile ? cardWidth + 10 + 58 * textScale : 222.0;
                return SizedBox(
                  height: shelfHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: results.albums.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(width: isMobile ? 10 : 14),
                    itemBuilder: (context, index) {
                      final album = results.albums[index];
                      return AlbumCard(
                        album: album,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openAlbum(album.id, title: album.name),
                      );
                    },
                  ),
                );
              },
            ),
          ],
          if (results.playlists.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              '相关歌单',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale =
                    MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.4);
                final cardWidth = responsiveHorizontalCardWidth(
                  constraints.maxWidth,
                  isMobile: isMobile,
                  desktopWidth: 160,
                  leftInset: 0,
                  mobileSpacing: 10,
                );
                final shelfHeight =
                    isMobile ? cardWidth + 10 + 58 * textScale : 222.0;
                return SizedBox(
                  height: shelfHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: results.playlists.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(width: isMobile ? 10 : 14),
                    itemBuilder: (context, index) {
                      final pl = results.playlists[index];
                      return PlaylistCard(
                        playlist: pl,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openPlaylist(pl.id, title: pl.name),
                      );
                    },
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 24),
          Text(
            '单曲',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (results.songs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                '未找到匹配歌曲',
                style: TextStyle(color: p.textSecondary),
              ),
            )
          else
            for (var i = 0; i < results.songs.length; i++)
              SongRow(
                index: i,
                song: results.songs[i],
                isPlaying: currentSongId == results.songs[i].id,
                isLiked: authState.likedSongIds.contains(results.songs[i].id),
                badgeText: localMusic.isDownloaded(results.songs[i].id)
                    ? '已下载'
                    : null,
                onTap: () => ref
                    .read(playerProvider.notifier)
                    .playQueue(results.songs, initialIndex: i),
                onToggleLike: authState.isLoggedIn
                    ? () async {
                        final res = await ref
                            .read(authProvider.notifier)
                            .toggleLike(results.songs[i].id);
                        if (context.mounted) {
                          showAppToast(context, res.message);
                        }
                      }
                    : null,
                onSecondaryTapUp: (details) => showSongContextMenu(
                  context: context,
                  ref: ref,
                  globalPosition: details.globalPosition,
                  song: results.songs[i],
                ),
                onMorePressed: (pos) => showSongContextMenu(
                  context: context,
                  ref: ref,
                  globalPosition: pos,
                  song: results.songs[i],
                ),
              ),
        ],
      ),
    );
  }
}

class _MobileSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onSubmit;
  final VoidCallback? onClear;

  const _MobileSearchBar({
    required this.controller,
    this.focusNode,
    required this.onSubmit,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.divider),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 15, color: p.textPrimary),
        onSubmitted: onSubmit,
        decoration: InputDecoration(
          hintText: '艺人、歌曲、专辑或歌单',
          hintStyle: TextStyle(fontSize: 14, color: p.textTertiary),
          prefixIcon: Icon(
            CupertinoIcons.search,
            size: 18,
            color: p.textSecondary,
          ),
          suffixIcon: onClear != null
              ? IconButton(
                  onPressed: onClear,
                  icon: Icon(
                    CupertinoIcons.xmark_circle_fill,
                    size: 17,
                    color: p.textTertiary,
                  ),
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
        ),
      ),
    );
  }
}

class _SearchArtistCard extends StatefulWidget {
  final ArtistItem artist;
  final double avatarSize;
  final VoidCallback onTap;

  const _SearchArtistCard({
    required this.artist,
    required this.avatarSize,
    required this.onTap,
  });

  @override
  State<_SearchArtistCard> createState() => _SearchArtistCardState();
}

class _SearchArtistCardState extends State<_SearchArtistCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final url = (widget.artist.picUrl ?? '').trim();
    final sub = widget.artist.albumSize > 0
        ? '${widget.artist.albumSize} 张专辑'
        : (widget.artist.alias.isNotEmpty ? widget.artist.alias.first : '');

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.avatarSize + 10,
          child: Column(
            children: [
              AnimatedScale(
                scale: _hovered ? 1.04 : 1.0,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                child: Container(
                  width: widget.avatarSize,
                  height: widget.avatarSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.surfaceElevated,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: url.startsWith('https://')
                        ? Image(
                            image: NeteaseNetworkImage(
                              '$url?param=200y200',
                              fallbackUrl: url,
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              CupertinoIcons.person_fill,
                              size: widget.avatarSize * 0.42,
                              color: p.textTertiary,
                            ),
                          )
                        : Icon(
                            CupertinoIcons.person_fill,
                            size: widget.avatarSize * 0.42,
                            color: p.textTertiary,
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.artist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
