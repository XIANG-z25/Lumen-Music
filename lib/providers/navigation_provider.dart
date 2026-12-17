import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/recommend/music_taste.dart';
import '../models/music_models.dart';
import 'queue_source.dart';
import 'recommend_provider.dart';

enum AppSection {
  listenNow,
  browse,
  search,
  libraryHome,
  favorites,
  createdPlaylists,
  subscribedPlaylists,
  subscribedAlbums,
  recentPlayed,
  localMusic,
  cloudDrive,
  playlist,
  album,
  artist,
  settings,

  /// Songs put together by the app, see [SongMix].
  mix,

  /// Playlists and songs of one [MusicTaste].
  taste,
}

enum NavTransition { tab, push, pop }

class NavigationState {
  final AppSection section;

  /// The tab the current page was opened from.
  final AppSection rootSection;
  final SongMixKey? selectedMix;
  final MusicTaste? selectedTaste;
  final MusicPlatform? sectionPlatform;
  final MediaTarget? selectedPlaylistTarget;
  final MediaTarget? selectedAlbumTarget;
  final MediaTarget? selectedArtistTarget;
  final String searchQuery;
  final bool showLyricsOverlay;
  final bool showQueueDrawer;
  final bool canGoBack;
  final NavTransition transition;
  final int searchFocusSeq;
  final bool searchFocusRequested;
  final int routeId;

  const NavigationState({
    this.section = AppSection.listenNow,
    this.rootSection = AppSection.listenNow,
    this.selectedMix,
    this.selectedTaste,
    this.sectionPlatform,
    this.selectedPlaylistTarget,
    this.selectedAlbumTarget,
    this.selectedArtistTarget,
    this.searchQuery = '',
    this.showLyricsOverlay = false,
    this.showQueueDrawer = false,
    this.canGoBack = false,
    this.transition = NavTransition.tab,
    this.searchFocusSeq = 0,
    this.searchFocusRequested = false,
    this.routeId = 0,
  });

  int? get selectedPlaylistId => selectedPlaylistTarget?.id;
  String? get selectedPlaylistTitle => selectedPlaylistTarget?.title;
  int? get selectedAlbumId => selectedAlbumTarget?.id;
  String? get selectedAlbumTitle => selectedAlbumTarget?.title;
  int? get selectedArtistId => selectedArtistTarget?.id;
  String? get selectedArtistTitle => selectedArtistTarget?.title;

  String get contentKey => switch (section) {
        AppSection.favorites ||
        AppSection.playlist =>
          '${section.name}-${selectedPlaylistTarget?.stableKey ?? 'none'}',
        AppSection.album =>
          '${section.name}-${selectedAlbumTarget?.stableKey ?? 'none'}',
        AppSection.artist =>
          '${section.name}-${selectedArtistTarget?.stableKey ?? 'none'}',
        AppSection.createdPlaylists ||
        AppSection.subscribedPlaylists ||
        AppSection.subscribedAlbums ||
        AppSection.cloudDrive =>
          '${section.name}-${sectionPlatform?.code ?? 'all'}',
        AppSection.mix =>
          '${section.name}-${selectedMix?.mix.id}-${selectedMix?.taste?.id}',
        AppSection.taste => '${section.name}-${selectedTaste?.id}',
        _ => section.name,
      };

  NavigationState copyWith({
    AppSection? section,
    AppSection? rootSection,
    SongMixKey? selectedMix,
    MusicTaste? selectedTaste,
    MusicPlatform? sectionPlatform,
    bool clearSectionPlatform = false,
    MediaTarget? selectedPlaylistTarget,
    MediaTarget? selectedAlbumTarget,
    MediaTarget? selectedArtistTarget,
    String? searchQuery,
    bool? showLyricsOverlay,
    bool? showQueueDrawer,
    bool? canGoBack,
    NavTransition? transition,
    int? searchFocusSeq,
    bool? searchFocusRequested,
    int? routeId,
  }) {
    return NavigationState(
      section: section ?? this.section,
      rootSection: rootSection ?? this.rootSection,
      selectedMix: selectedMix ?? this.selectedMix,
      selectedTaste: selectedTaste ?? this.selectedTaste,
      sectionPlatform: clearSectionPlatform
          ? null
          : (sectionPlatform ?? this.sectionPlatform),
      selectedPlaylistTarget:
          selectedPlaylistTarget ?? this.selectedPlaylistTarget,
      selectedAlbumTarget: selectedAlbumTarget ?? this.selectedAlbumTarget,
      selectedArtistTarget: selectedArtistTarget ?? this.selectedArtistTarget,
      searchQuery: searchQuery ?? this.searchQuery,
      showLyricsOverlay: showLyricsOverlay ?? this.showLyricsOverlay,
      showQueueDrawer: showQueueDrawer ?? this.showQueueDrawer,
      canGoBack: canGoBack ?? this.canGoBack,
      transition: transition ?? this.transition,
      searchFocusSeq: searchFocusSeq ?? this.searchFocusSeq,
      searchFocusRequested: searchFocusRequested ?? this.searchFocusRequested,
      routeId: routeId ?? this.routeId,
    );
  }
}

class NavigationNotifier extends Notifier<NavigationState> {
  final List<NavigationState> _history = [];
  int _nextRouteId = 1;

  /// Where the listener left the other tabs: the open page, then its history.
  final Map<AppSection, (NavigationState, List<NavigationState>)> _tabs = {};

  @override
  NavigationState build() => const NavigationState();

  void _pushHistory() {
    _history.add(state);
    if (_history.length > 30) {
      _history.removeAt(0);
    }
  }

  /// Switches to a tab as it was left. On the open tab, returns to its first
  /// page.
  void selectTab(AppSection root) {
    if (state.rootSection == root) {
      goToSection(root);
      return;
    }
    _tabs[state.rootSection] = (state, List.of(_history));
    final saved = _tabs.remove(root);
    if (saved == null) {
      goToSection(root);
      return;
    }
    final (page, history) = saved;
    _history
      ..clear()
      ..addAll(history);
    state = page.copyWith(
      showLyricsOverlay: false,
      showQueueDrawer: false,
      transition: NavTransition.tab,
      searchFocusSeq: state.searchFocusSeq,
      searchFocusRequested: false,
    );
  }

  void goToSection(AppSection section, {MusicPlatform? platform}) {
    _history.clear();
    final sameRoot =
        state.section == section && state.sectionPlatform == platform;
    state = state.copyWith(
      section: section,
      rootSection: section,
      sectionPlatform: platform,
      clearSectionPlatform: platform == null,
      searchQuery: section == AppSection.search ? '' : null,
      showLyricsOverlay: false,
      canGoBack: false,
      transition: NavTransition.tab,
      searchFocusRequested: false,
      routeId: sameRoot ? state.routeId : _nextRouteId++,
    );
  }

  void pushSection(AppSection section, {MusicPlatform? platform}) {
    if (state.section == section && state.sectionPlatform == platform) return;
    _pushHistory();
    state = state.copyWith(
      section: section,
      sectionPlatform: platform,
      clearSectionPlatform: platform == null,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void setSectionPlatform(MusicPlatform? platform) {
    state = state.copyWith(
      sectionPlatform: platform,
      clearSectionPlatform: platform == null,
    );
  }

  void openMix(SongMix mix, {MusicTaste? taste}) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.mix,
      selectedMix: (mix: mix, taste: taste),
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void openTaste(MusicTaste taste) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.taste,
      selectedTaste: taste,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void openPlaylistTarget(MediaTarget target) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.playlist,
      selectedPlaylistTarget: target,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void openPlaylistItem(PlaylistItem playlist) =>
      openPlaylistTarget(playlist.toTarget());

  void openPlaylist(
    int id, {
    String? title,
    MusicPlatform platform = MusicPlatform.netease,
    String? sourceId,
    int dirId = 0,
    int listId = 0,
    bool isChart = false,
    bool isLikedPlaylist = false,
  }) {
    openPlaylistTarget(
      MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        dirId: dirId,
        listId: listId,
        title: title,
        isChart: isChart,
        isLikedPlaylist: isLikedPlaylist,
      ),
    );
  }

  void openAlbumTarget(MediaTarget target) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.album,
      selectedAlbumTarget: target,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void openAlbumItem(AlbumItem album) => openAlbumTarget(album.toTarget());

  void openAlbum(
    int id, {
    String? title,
    MusicPlatform platform = MusicPlatform.netease,
    String? sourceId,
  }) {
    openAlbumTarget(
      MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        title: title,
      ),
    );
  }

  void openArtistTarget(MediaTarget target) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.artist,
      selectedArtistTarget: target,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void openArtistItem(ArtistItem artist) => openArtistTarget(artist.toTarget());

  void openArtist(
    int id, {
    String? title,
    MusicPlatform platform = MusicPlatform.netease,
    String? sourceId,
  }) {
    openArtistTarget(
      MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        title: title,
      ),
    );
  }

  void openSearch(String query) {
    final alreadyOnSearch = state.section == AppSection.search;
    final queryChanged = state.searchQuery != query;
    if (!alreadyOnSearch || queryChanged) {
      _pushHistory();
    }
    state = state.copyWith(
      section: AppSection.search,
      searchQuery: query,
      showLyricsOverlay: false,
      canGoBack: _history.isNotEmpty,
      transition: alreadyOnSearch ? NavTransition.tab : NavTransition.push,
      searchFocusRequested: false,
      routeId: (!alreadyOnSearch || queryChanged) ? _nextRouteId++ : state.routeId,
    );
  }

  void requestSearchFocus() {
    _history.clear();
    final changedSection = state.section != AppSection.search;
    state = state.copyWith(
      section: AppSection.search,
      rootSection: AppSection.search,
      showLyricsOverlay: false,
      canGoBack: false,
      transition: NavTransition.tab,
      searchFocusSeq: state.searchFocusSeq + 1,
      searchFocusRequested: true,
      routeId: changedSection ? _nextRouteId++ : state.routeId,
    );
  }

  void consumeSearchFocus() {
    if (!state.searchFocusRequested) return;
    state = state.copyWith(searchFocusRequested: false);
  }

  void openSettings() {
    if (state.section == AppSection.settings) return;
    _pushHistory();
    state = state.copyWith(
      section: AppSection.settings,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
      routeId: _nextRouteId++,
    );
  }

  void goBack() {
    if (_history.isEmpty) return;
    final prev = _history.removeLast();
    state = prev.copyWith(
      showLyricsOverlay: false,
      showQueueDrawer: state.showQueueDrawer,
      canGoBack: _history.isNotEmpty,
      transition: NavTransition.pop,
      searchFocusRequested: false,
    );
  }

  /// Goes to the page a song in the queue came from.
  void openSource(QueueSource source) {
    toggleLyricsOverlay(false);
    if (QueueSource.ofPage(state) == source) return;
    final target = source.target;
    final mix = source.mix;
    switch (source.section) {
      case AppSection.playlist when target != null:
        openPlaylistTarget(target);
      case AppSection.album when target != null:
        openAlbumTarget(target);
      case AppSection.artist when target != null:
        openArtistTarget(target);
      case AppSection.mix when mix != null:
        openMix(mix.mix, taste: mix.taste);
      default:
        pushSection(source.section);
    }
  }

  void toggleLyricsOverlay([bool? value]) {
    state = state.copyWith(
      showLyricsOverlay: value ?? !state.showLyricsOverlay,
    );
  }

  void toggleQueueDrawer([bool? value]) {
    state = state.copyWith(
      showQueueDrawer: value ?? !state.showQueueDrawer,
    );
  }
}

final navigationProvider =
    NotifierProvider<NavigationNotifier, NavigationState>(
  NavigationNotifier.new,
);
