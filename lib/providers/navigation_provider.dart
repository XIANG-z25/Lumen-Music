import 'package:flutter_riverpod/flutter_riverpod.dart';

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
}

enum NavTransition { tab, push, pop }

class NavigationState {
  final AppSection section;
  final int? selectedPlaylistId;
  final String? selectedPlaylistTitle;
  final int? selectedAlbumId;
  final String? selectedAlbumTitle;
  final int? selectedArtistId;
  final String? selectedArtistTitle;
  final String searchQuery;
  final bool showLyricsOverlay;
  final bool showQueueDrawer;
  final bool canGoBack;
  final NavTransition transition;
  final int searchFocusSeq;
  final bool searchFocusRequested;

  const NavigationState({
    this.section = AppSection.listenNow,
    this.selectedPlaylistId,
    this.selectedPlaylistTitle,
    this.selectedAlbumId,
    this.selectedAlbumTitle,
    this.selectedArtistId,
    this.selectedArtistTitle,
    this.searchQuery = '',
    this.showLyricsOverlay = false,
    this.showQueueDrawer = false,
    this.canGoBack = false,
    this.transition = NavTransition.tab,
    this.searchFocusSeq = 0,
    this.searchFocusRequested = false,
  });

  String get contentKey => switch (section) {
        AppSection.favorites ||
        AppSection.playlist =>
          '${section.name}-${selectedPlaylistId ?? 'none'}',
        AppSection.album => '${section.name}-${selectedAlbumId ?? 'none'}',
        AppSection.artist => '${section.name}-${selectedArtistId ?? 'none'}',
        _ => section.name,
      };

  NavigationState copyWith({
    AppSection? section,
    int? selectedPlaylistId,
    String? selectedPlaylistTitle,
    int? selectedAlbumId,
    String? selectedAlbumTitle,
    int? selectedArtistId,
    String? selectedArtistTitle,
    String? searchQuery,
    bool? showLyricsOverlay,
    bool? showQueueDrawer,
    bool? canGoBack,
    NavTransition? transition,
    int? searchFocusSeq,
    bool? searchFocusRequested,
  }) {
    return NavigationState(
      section: section ?? this.section,
      selectedPlaylistId: selectedPlaylistId ?? this.selectedPlaylistId,
      selectedPlaylistTitle:
          selectedPlaylistTitle ?? this.selectedPlaylistTitle,
      selectedAlbumId: selectedAlbumId ?? this.selectedAlbumId,
      selectedAlbumTitle: selectedAlbumTitle ?? this.selectedAlbumTitle,
      selectedArtistId: selectedArtistId ?? this.selectedArtistId,
      selectedArtistTitle: selectedArtistTitle ?? this.selectedArtistTitle,
      searchQuery: searchQuery ?? this.searchQuery,
      showLyricsOverlay: showLyricsOverlay ?? this.showLyricsOverlay,
      showQueueDrawer: showQueueDrawer ?? this.showQueueDrawer,
      canGoBack: canGoBack ?? this.canGoBack,
      transition: transition ?? this.transition,
      searchFocusSeq: searchFocusSeq ?? this.searchFocusSeq,
      searchFocusRequested: searchFocusRequested ?? this.searchFocusRequested,
    );
  }
}

class NavigationNotifier extends Notifier<NavigationState> {
  final List<NavigationState> _history = [];

  @override
  NavigationState build() => const NavigationState();

  void _pushHistory() {
    _history.add(state);
    if (_history.length > 30) {
      _history.removeAt(0);
    }
  }

  void goToSection(AppSection section) {
    _history.clear();
    state = state.copyWith(
      section: section,
      showLyricsOverlay: false,
      canGoBack: false,
      transition: NavTransition.tab,
      searchFocusRequested: false,
    );
  }

  void pushSection(AppSection section) {
    if (state.section == section) return;
    _pushHistory();
    state = state.copyWith(
      section: section,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
    );
  }

  void openPlaylist(int id, {String? title}) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.playlist,
      selectedPlaylistId: id,
      selectedPlaylistTitle: title,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
    );
  }

  void openAlbum(int id, {String? title}) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.album,
      selectedAlbumId: id,
      selectedAlbumTitle: title,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
    );
  }

  void openArtist(int id, {String? title}) {
    _pushHistory();
    state = state.copyWith(
      section: AppSection.artist,
      selectedArtistId: id,
      selectedArtistTitle: title,
      showLyricsOverlay: false,
      canGoBack: true,
      transition: NavTransition.push,
      searchFocusRequested: false,
    );
  }

  void openSearch(String query) {
    final alreadyOnSearch = state.section == AppSection.search;
    if (!alreadyOnSearch || state.searchQuery != query) {
      _pushHistory();
    }
    state = state.copyWith(
      section: AppSection.search,
      searchQuery: query,
      showLyricsOverlay: false,
      canGoBack: _history.isNotEmpty,
      transition: alreadyOnSearch ? NavTransition.tab : NavTransition.push,
      searchFocusRequested: false,
    );
  }

  void requestSearchFocus() {
    _history.clear();
    state = state.copyWith(
      section: AppSection.search,
      showLyricsOverlay: false,
      canGoBack: false,
      transition: NavTransition.tab,
      searchFocusSeq: state.searchFocusSeq + 1,
      searchFocusRequested: true,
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
