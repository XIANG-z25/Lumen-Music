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
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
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
  MusicPlatform? _platformFilter;
  int _categoryFilter = 0; // 0:全部 1:单曲 2:歌单 3:艺人 4:专辑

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
          Row(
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
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => showPlatformAccountMenu(context),
                child: _SearchModePill(
                  aggregationMode: ref.watch(settingsProvider).aggregationMode,
                  platform: ref.watch(effectivePlatformProvider),
                  compact: true,
                ),
              ),
            ],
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
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final authState = ref.watch(authProvider);
    final localMusic = ref.watch(localMusicProvider);
    final settings = ref.watch(settingsProvider);
    final activePlatform = ref.watch(effectivePlatformProvider);

    return asyncResults.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Text(
          '搜索失败: $err',
          style: TextStyle(color: p.textSecondary),
        ),
      ),
      data: (results) {
        final effectivePlatformFilter =
            settings.aggregationMode ? _platformFilter : null;
        final displayed = results.filteredBy(effectivePlatformFilter);
        final showArtists = (_categoryFilter == 0 || _categoryFilter == 3) &&
            displayed.artists.isNotEmpty;
        final showAlbums = (_categoryFilter == 0 || _categoryFilter == 4) &&
            displayed.albums.isNotEmpty;
        final showPlaylists = (_categoryFilter == 0 || _categoryFilter == 2) &&
            displayed.playlists.isNotEmpty;
        final showSongs = _categoryFilter == 0 || _categoryFilter == 1;

        return ListView(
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    '搜索「${widget.query}」',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isMobile ? 24 : 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => showPlatformAccountMenu(context),
                  child: _SearchModePill(
                    aggregationMode: settings.aggregationMode,
                    platform: activePlatform,
                    compact: isMobile,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Divider(color: p.divider, height: 1),
            if (settings.aggregationMode) ...[
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _SearchFilterChip(
                      label: '全平台',
                      selected: _platformFilter == null,
                      accent: p.accent,
                      p: p,
                      onTap: () => setState(() => _platformFilter = null),
                    ),
                    for (final platform in MusicPlatform.values) ...[
                      const SizedBox(width: 8),
                      _SearchFilterChip(
                        label: '${platform.code} ${platform.label}',
                        selected: _platformFilter == platform,
                        accent: Color(platform.colorValue),
                        p: p,
                        onTap: () => setState(() => _platformFilter = platform),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _SearchFilterChip(
                    label: '全部',
                    selected: _categoryFilter == 0,
                    accent: p.accent,
                    p: p,
                    onTap: () => setState(() => _categoryFilter = 0),
                  ),
                  const SizedBox(width: 8),
                  _SearchFilterChip(
                    label: '单曲 (${displayed.songs.length})',
                    selected: _categoryFilter == 1,
                    accent: p.accent,
                    p: p,
                    onTap: () => setState(() => _categoryFilter = 1),
                  ),
                  const SizedBox(width: 8),
                  _SearchFilterChip(
                    label: '歌单 (${displayed.playlists.length})',
                    selected: _categoryFilter == 2,
                    accent: p.accent,
                    p: p,
                    onTap: () => setState(() => _categoryFilter = 2),
                  ),
                  const SizedBox(width: 8),
                  _SearchFilterChip(
                    label: '艺人 (${displayed.artists.length})',
                    selected: _categoryFilter == 3,
                    accent: p.accent,
                    p: p,
                    onTap: () => setState(() => _categoryFilter = 3),
                  ),
                  const SizedBox(width: 8),
                  _SearchFilterChip(
                    label: '专辑 (${displayed.albums.length})',
                    selected: _categoryFilter == 4,
                    accent: p.accent,
                    p: p,
                    onTap: () => setState(() => _categoryFilter = 4),
                  ),
                ],
              ),
            ),
            if (showArtists) ...[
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
                  itemCount: displayed.artists.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(width: isMobile ? 12 : 18),
                  itemBuilder: (context, index) {
                    final artist = displayed.artists[index];
                    return _SearchArtistCard(
                      artist: artist,
                      avatarSize: isMobile ? 76 : 96,
                      onTap: () => ref
                          .read(navigationProvider.notifier)
                          .openArtistItem(artist),
                    );
                  },
                ),
              ),
            ] else if (_categoryFilter == 3) ...[
              const SizedBox(height: 28),
              Center(
                child: Text(
                  '未找到匹配艺人',
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ],
            if (showAlbums) ...[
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
                  final textScale = MediaQuery.textScalerOf(context)
                      .scale(1.0)
                      .clamp(1.0, 1.4);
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
                      itemCount: displayed.albums.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(width: isMobile ? 10 : 14),
                      itemBuilder: (context, index) {
                        final album = displayed.albums[index];
                        return AlbumCard(
                          album: album,
                          width: cardWidth,
                          onTap: () => ref
                              .read(navigationProvider.notifier)
                              .openAlbumItem(album),
                        );
                      },
                    ),
                  );
                },
              ),
            ] else if (_categoryFilter == 4) ...[
              const SizedBox(height: 28),
              Center(
                child: Text(
                  '未找到匹配专辑',
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ],
            if (showPlaylists) ...[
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
                  final textScale = MediaQuery.textScalerOf(context)
                      .scale(1.0)
                      .clamp(1.0, 1.4);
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
                      itemCount: displayed.playlists.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(width: isMobile ? 10 : 14),
                      itemBuilder: (context, index) {
                        final pl = displayed.playlists[index];
                        return PlaylistCard(
                          playlist: pl,
                          width: cardWidth,
                          onTap: () => ref
                              .read(navigationProvider.notifier)
                              .openPlaylistItem(pl),
                        );
                      },
                    ),
                  );
                },
              ),
            ] else if (_categoryFilter == 2) ...[
              const SizedBox(height: 28),
              Center(
                child: Text(
                  '未找到匹配歌单',
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ],
            if (showSongs) ...[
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
              if (displayed.songs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    '未找到匹配歌曲',
                    style: TextStyle(color: p.textSecondary),
                  ),
                )
              else
                for (var i = 0; i < displayed.songs.length; i++)
                  SongRow(
                    index: i,
                    song: displayed.songs[i],
                    isPlaying: currentSongKey == displayed.songs[i].uniqueKey,
                    isLiked: authState.isSongLiked(displayed.songs[i]),
                    badgeText: localMusic.isDownloaded(
                      displayed.songs[i].id,
                      uniqueKey: displayed.songs[i].uniqueKey,
                    )
                        ? '已下载'
                        : null,
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .playQueue(displayed.songs, initialIndex: i),
                    onToggleLike:
                        authState.isPlatformLoggedIn(displayed.songs[i].platform)
                            ? () async {
                                final res = await ref
                                    .read(authProvider.notifier)
                                    .toggleLikeSong(displayed.songs[i]);
                                if (context.mounted) {
                                  showAppToast(context, res.message);
                                }
                              }
                            : null,
                    onSecondaryTapUp: (details) => showSongContextMenu(
                      context: context,
                      ref: ref,
                      globalPosition: details.globalPosition,
                      song: displayed.songs[i],
                    ),
                    onMorePressed: (pos) => showSongContextMenu(
                      context: context,
                      ref: ref,
                      globalPosition: pos,
                      song: displayed.songs[i],
                    ),
                  ),
            ],
          ],
        );
      },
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
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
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
                        child: url.startsWith('http://') ||
                                url.startsWith('https://')
                            ? Builder(
                                builder: (context) {
                                  final resolved =
                                      NeteaseNetworkImage.resolveArtworkUrl(
                                    url,
                                    targetPx: 200,
                                  );
                                  return Image(
                                    image: NeteaseNetworkImage(
                                      resolved.primary,
                                      fallbackUrl: resolved.fallback,
                                    ),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      CupertinoIcons.person_fill,
                                      size: widget.avatarSize * 0.42,
                                      color: p.textTertiary,
                                    ),
                                  );
                                },
                              )
                            : Icon(
                                CupertinoIcons.person_fill,
                                size: widget.avatarSize * 0.42,
                                color: p.textTertiary,
                              ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: PlatformBadge(
                        platform: widget.artist.platform,
                        compact: true,
                        solid: true,
                      ),
                    ),
                  ],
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

class _SearchModePill extends StatelessWidget {
  final bool aggregationMode;
  final MusicPlatform platform;
  final bool compact;

  const _SearchModePill({
    required this.aggregationMode,
    required this.platform,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!aggregationMode) {
      return PlatformLabelChip(platform: platform, compact: compact);
    }
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.accent.withValues(alpha: 0.35)),
      ),
      child: Text(
        '全平台聚合',
        style: TextStyle(
          fontSize: compact ? 11 : 11.5,
          fontWeight: FontWeight.w600,
          color: p.accent,
        ),
      ),
    );
  }
}

class _SearchFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final ThemePalette p;
  final VoidCallback onTap;

  const _SearchFilterChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.p,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : p.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? accent : p.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : p.textPrimary,
          ),
        ),
      ),
    );
  }
}
