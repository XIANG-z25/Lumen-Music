import 'dart:async';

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
import '../../theme/phone_text_scale.dart';
import '../widgets/album_art.dart';
import '../widgets/media_shelf.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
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
  MusicPlatform? _hotPlatformTab; // null means show all platforms / active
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
    _controller.text = trimmed;
    unawaited(ref.read(settingsProvider.notifier).addSearchHistory(trimmed));
    ref.read(navigationProvider.notifier).openSearch(trimmed);
  }

  void _clearToDiscovery() {
    _controller.clear();
    ref.read(navigationProvider.notifier).goToSection(AppSection.search);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final bottomPad = isMobile ? kMobileBarsExtent : 48.0;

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
      return _buildDiscoveryView(context, p, isMobile, hPad, bottomPad);
    }

    final asyncResults = ref.watch(searchResultsProvider(widget.query));
    final currentSongKey =
        ref.watch(playerProvider.select((s) => s.currentSong?.uniqueKey));
    final authState = ref.watch(authProvider);
    final downloadedKeys = ref.watch(downloadedSongKeysProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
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
            aggregationMode ? _platformFilter : null;
        final displayed = results.filteredBy(effectivePlatformFilter);
        final showArtists = (_categoryFilter == 0 || _categoryFilter == 3) &&
            displayed.artists.isNotEmpty;
        final showAlbums = (_categoryFilter == 0 || _categoryFilter == 4) &&
            displayed.albums.isNotEmpty;
        final showPlaylists = (_categoryFilter == 0 || _categoryFilter == 2) &&
            displayed.playlists.isNotEmpty;
        final songs = displayed.songs;
        // Most searches are for a song. On a phone the shelves would push the
        // songs off the screen, so the best matches come first there.
        final songsOnTop =
            isMobile && _categoryFilter == 0 && songs.isNotEmpty;
        final topSongs = songs.take(5).toList();
        final showSongs =
            _categoryFilter == 1 || (_categoryFilter == 0 && !songsOnTop);
        final header = <Widget>[
            _SearchInputBar(
              controller: _controller,
              focusNode: _searchFocusNode,
              onSubmit: _submit,
              onClear: _clearToDiscovery,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '搜索「${widget.query}」',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isMobile ? 22 : 26,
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
                    aggregationMode: aggregationMode,
                    platform: activePlatform,
                    compact: isMobile,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Divider(color: p.divider, height: 1),
            if (aggregationMode) ...[
              const SizedBox(height: 12),
              SingleChildScrollView(
                key: const PageStorageKey('search-platforms'),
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
                        accent: p.accent,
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
              key: const PageStorageKey('search-types'),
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
            if (songsOnTop) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Text(
                    '单曲',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (songs.length > topSongs.length)
                    TextButton(
                      onPressed: () => setState(() => _categoryFilter = 1),
                      child: Text(
                        '查看全部',
                        style: TextStyle(fontSize: 14, color: p.accent),
                      ),
                    ),
                ],
              ),
              for (var i = 0; i < topSongs.length; i++)
                SongTile(
                  song: topSongs[i],
                  onTap: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(songs, initialIndex: i),
                ),
            ],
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
                  key: const PageStorageKey('search-artists'),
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
                  final textScale = shelfTextScale(context);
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
                      key: const PageStorageKey('search-albums'),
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
                  final textScale = shelfTextScale(context);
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
                      key: const PageStorageKey('search-playlists'),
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
            ],
        ];

        return CustomScrollView(
          key: RouteStorageScope.scrollKey(context, 'search_results'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, isMobile ? 16 : 24, hPad, 0),
              sliver: SliverList.list(children: header),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
              sliver: SongSliverList(
                itemCount: showSongs ? songs.length : 0,
                itemBuilder: (context, i) {
                  final song = songs[i];
                  return SongRow(
                    index: i,
                    song: song,
                    isPlaying: currentSongKey == song.uniqueKey,
                    isLiked: authState.isSongLiked(song),
                    badgeText:
                        downloadedKeys.contains(song.uniqueKey) ? '已下载' : null,
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .playQueue(songs, initialIndex: i),
                    onToggleLike: authState.isPlatformLoggedIn(song.platform)
                        ? () async {
                            final res = await ref
                                .read(authProvider.notifier)
                                .toggleLikeSong(song);
                            if (context.mounted) {
                              showAppToast(context, res.message);
                            }
                          }
                        : null,
                    onSecondaryTapUp: (details) => showSongContextMenu(
                      context: context,
                      ref: ref,
                      globalPosition: details.globalPosition,
                      song: song,
                    ),
                    onMorePressed: (pos) => showSongContextMenu(
                      context: context,
                      ref: ref,
                      globalPosition: pos,
                      song: song,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDiscoveryView(
    BuildContext context,
    ThemePalette p,
    bool isMobile,
    double hPad,
    double bottomPad,
  ) {
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);
    final history =
        ref.watch(settingsProvider.select((s) => s.searchHistory));

    // Categories shown in hot search tabs: active platform + all 3 official boards
    final selectedBoardTab = aggregationMode
        ? _hotPlatformTab
        : (_hotPlatformTab ?? activePlatform);

    final visiblePlatforms = selectedBoardTab != null
        ? <MusicPlatform>[selectedBoardTab]
        : MusicPlatform.values;

    return ListView(
      key: RouteStorageScope.scrollKey(context, 'search_discovery'),
      padding: EdgeInsets.fromLTRB(
        hPad,
        isMobile ? 16 : 24,
        hPad,
        bottomPad,
      ),
      children: [
        Row(
          children: [
            const PageTitle('搜索'),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => showPlatformAccountMenu(context),
              child: _SearchModePill(
                aggregationMode: aggregationMode,
                platform: activePlatform,
                compact: isMobile,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: '刷新官方热搜',
              onPressed: () {
                for (final plat in MusicPlatform.values) {
                  ref.invalidate(platformHotSearchProvider(plat));
                }
              },
              icon: Icon(
                CupertinoIcons.refresh,
                size: 18,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _SearchInputBar(
          controller: _controller,
          focusNode: _searchFocusNode,
          onSubmit: _submit,
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 22),
          Row(
            children: [
              Icon(CupertinoIcons.clock_fill, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text(
                '最近搜索',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () =>
                    ref.read(settingsProvider.notifier).clearSearchHistory(),
                icon: Icon(
                  CupertinoIcons.trash,
                  size: 13,
                  color: p.textSecondary,
                ),
                label: Text(
                  '清空记录',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kw in history)
                _HistoryChip(
                  keyword: kw,
                  onTap: () => _submit(kw),
                  onDelete: () => ref
                      .read(settingsProvider.notifier)
                      .removeSearchHistoryItem(kw),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Row(
          children: [
            Icon(CupertinoIcons.flame_fill, size: 17, color: p.accent),
            const SizedBox(width: 6),
            Text(
              '官方热搜榜',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '实时同步各平台热搜',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: p.textTertiary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          key: const PageStorageKey('search-boards'),
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _SearchFilterChip(
                label: '全部官方榜单',
                selected: selectedBoardTab == null,
                accent: p.accent,
                p: p,
                onTap: () => setState(() => _hotPlatformTab = null),
              ),
              for (final plat in MusicPlatform.values) ...[
                const SizedBox(width: 8),
                _SearchFilterChip(
                  label: '${plat.code} ${plat.shortLabel}热搜',
                  selected: selectedBoardTab == plat,
                  accent: p.accent,
                  p: p,
                  onTap: () => setState(() => _hotPlatformTab = plat),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final multiColumn =
                !isMobile && visiblePlatforms.length > 1 && constraints.maxWidth >= 780;
            if (!multiColumn) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final plat in visiblePlatforms) ...[
                    _PlatformHotBoardCard(
                      platform: plat,
                      onKeywordTap: _submit,
                      compact: isMobile,
                    ),
                    if (plat != visiblePlatforms.last) const SizedBox(height: 16),
                  ],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < visiblePlatforms.length; i++) ...[
                  Expanded(
                    child: _PlatformHotBoardCard(
                      platform: visiblePlatforms[i],
                      onKeywordTap: _submit,
                      compact: true,
                    ),
                  ),
                  if (i < visiblePlatforms.length - 1) const SizedBox(width: 14),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _HistoryChip extends StatelessWidget {
  final String keyword;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _HistoryChip({
    required this.keyword,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              child: Text(
                keyword,
                style: TextStyle(
                  fontSize: 13,
                  color: p.textPrimary,
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDelete,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 9, 6),
              child: Icon(
                CupertinoIcons.xmark,
                size: 12,
                color: p.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformHotBoardCard extends ConsumerWidget {
  final MusicPlatform platform;
  final ValueChanged<String> onKeywordTap;
  final bool compact;

  const _PlatformHotBoardCard({
    required this.platform,
    required this.onKeywordTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final platColor = p.accent;
    final hotAsync = ref.watch(platformHotSearchProvider(platform));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PlatformBadge(platform: platform),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${platform.label}热搜',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (hotAsync.isLoading)
                const CupertinoActivityIndicator(radius: 8)
              else
                GestureDetector(
                  onTap: () => ref.invalidate(platformHotSearchProvider(platform)),
                  child: Icon(
                    CupertinoIcons.refresh,
                    size: 14,
                    color: p.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: p.divider, height: 1),
          const SizedBox(height: 8),
          hotAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CupertinoActivityIndicator(radius: 10)),
            ),
            error: (_, _) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: TextButton(
                  onPressed: () =>
                      ref.invalidate(platformHotSearchProvider(platform)),
                  child: Text(
                    '热搜加载失败，点击重试',
                    style: TextStyle(fontSize: 12.5, color: p.accent),
                  ),
                ),
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      '暂无官方热搜数据',
                      style: TextStyle(fontSize: 12.5, color: p.textTertiary),
                    ),
                  ),
                );
              }
              return _HotSearchGrid(
                items: items,
                platColor: platColor,
                compact: compact,
                onTap: onKeywordTap,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HotSearchGrid extends StatelessWidget {
  final List<HotSearchItem> items;
  final Color platColor;
  final bool compact;
  final ValueChanged<String> onTap;

  const _HotSearchGrid({
    required this.items,
    required this.platColor,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shown = items.take(compact ? 16 : 20).toList();

    Widget buildRow(int index, HotSearchItem item) {
      final isTop = index < 3;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(item.keyword),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isTop ? FontWeight.w800 : FontWeight.w600,
                    color: isTop ? platColor : p.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.keyword,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  isTop ? FontWeight.w600 : FontWeight.w400,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        if (item.badgeLabel.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: platColor.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              item.badgeLabel,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: platColor,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.description.isNotEmpty &&
                        item.description != '正在热搜') ...[
                      const SizedBox(height: 1),
                      Text(
                        item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: p.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (compact) {
      return Column(
        children: [
          for (var i = 0; i < shown.length; i++) buildRow(i, shown[i]),
        ],
      );
    }

    // Two balanced columns on wide view
    final half = (shown.length + 1) ~/ 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            children: [
              for (var i = 0; i < half; i++) buildRow(i, shown[i]),
            ],
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            children: [
              for (var i = half; i < shown.length; i++) buildRow(i, shown[i]),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchInputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onSubmit;
  final VoidCallback? onClear;

  const _SearchInputBar({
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
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.outline),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 15, height: 1.2, color: p.textPrimary),
        onSubmitted: onSubmit,
        decoration: InputDecoration(
          isDense: true,
          hintText: '艺人、歌曲、专辑或歌单',
          hintStyle: TextStyle(
            fontSize: 14,
            height: 1.2,
            color: p.textTertiary,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: Icon(
              CupertinoIcons.search,
              size: 18,
              color: p.textSecondary,
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 42,
          ),
          suffixIcon: onClear != null
              ? IconButton(
                  tooltip: '返回搜索发现页',
                  onPressed: onClear,
                  icon: Icon(
                    CupertinoIcons.xmark_circle_fill,
                    size: 17,
                    color: p.textTertiary,
                  ),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 42,
          ),
          border: InputBorder.none,
          contentPadding: EdgeInsets.only(
            right: onClear != null ? 4 : 14,
            top: 0,
            bottom: 0,
          ),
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
                                      decodePx: 300,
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
          border: Border.all(color: selected ? accent : p.outline),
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
