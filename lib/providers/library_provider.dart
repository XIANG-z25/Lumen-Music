import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/music_platform_service.dart';
import '../core/api/netease_client.dart';
import '../core/recommend/song_mixer.dart';
import '../models/music_models.dart';
import 'auth_provider.dart';
import 'settings_provider.dart';

class ListenNowData {
  final List<PlaylistItem> personalizedPlaylists;
  final List<SongItem> dailySongs;

  const ListenNowData({
    required this.personalizedPlaylists,
    required this.dailySongs,
  });
}

/// Resolves which platform powers single-platform mode when `aggregationMode == false`.
final effectivePlatformProvider = Provider<MusicPlatform>((ref) {
  final preferred = ref.watch(settingsProvider.select((s) => s.activePlatform));
  final loggedIn = ref.watch(loggedInPlatformsProvider);
  if (loggedIn.contains(preferred) || loggedIn.isEmpty) return preferred;
  return loggedIn.first;
});

/// Logged-in platforms, notifying only when the actual set changes.
///
/// [authProvider] also changes on every like, playlist sync and loading flag;
/// anything that triggers network requests must depend on this instead.
final loggedInPlatformsProvider = Provider<List<MusicPlatform>>((ref) {
  final codes = ref.watch(
    authProvider.select(
      (a) => a.loggedInPlatforms.map((p) => p.code).join(','),
    ),
  );
  if (codes.isEmpty) return const [];
  return [for (final code in codes.split(',')) MusicPlatform.fromCode(code)];
});

List<T> _interleaveLists<T>(List<List<T>> lists) {
  final out = <T>[];
  var maxLen = 0;
  for (final l in lists) {
    if (l.length > maxLen) maxLen = l.length;
  }
  for (var i = 0; i < maxLen; i++) {
    for (final l in lists) {
      if (i < l.length) out.add(l[i]);
    }
  }
  return out;
}

/// Artists the listener does not want to be recommended, as [artistKey]s.
final mutedArtistKeysProvider = Provider<Set<String>>((ref) {
  // Compared as text: loading the settings creates an equal but new list, which
  // must not send every request again.
  final names =
      ref.watch(settingsProvider.select((s) => s.mutedArtists.join('\n')));
  return {
    for (final name in names.split('\n'))
      if (name.isNotEmpty) artistKey(name),
  };
});

/// What the platforms recommend for the logged-in accounts.
final listenNowProvider = FutureProvider<ListenNowData>((ref) async {
  final aggregationMode =
      ref.watch(settingsProvider.select((s) => s.aggregationMode));
  // Re-fetch when an account is switched, not on every like or playlist sync.
  ref.watch(
    authProvider.select(
      (a) => [
        for (final p in a.loggedInPlatforms)
          '${p.code}${a.profileFor(p)?.userId}',
      ].join(','),
    ),
  );
  final loggedIn = ref.watch(loggedInPlatformsProvider);
  final activePlatform = ref.watch(effectivePlatformProvider);
  final service = MusicPlatformService.instance;
  final muted = ref.watch(mutedArtistKeysProvider);
  // Platforms tend to send several songs by the same artist in a row.
  List<SongItem> spread(List<List<SongItem>> sources) =>
      mixSongs(sources, muted: muted, keepRest: true);

  if (!aggregationMode) {
    final playlistsFuture = service
        .getRecommendPlaylists(activePlatform, limit: 12)
        .catchError((_) => <PlaylistItem>[]);
    final dailyFuture = loggedIn.contains(activePlatform)
        ? service.getDailySongs(activePlatform).catchError((_) => <SongItem>[])
        : Future.value(<SongItem>[]);
    final (playlists, daily) = await (playlistsFuture, dailyFuture).wait;
    return ListenNowData(
      personalizedPlaylists: playlists,
      dailySongs: spread([daily]),
    );
  }

  // Aggregation Mode: gather recommendations across all 3 platforms (and personalized daily songs for logged-in ones).
  final recFutures = MusicPlatform.values
      .map(
        (p) => service
            .getRecommendPlaylists(p, limit: 8)
            .catchError((_) => <PlaylistItem>[]),
      )
      .toList();

  final dailySources =
      loggedIn.isNotEmpty ? loggedIn : MusicPlatform.values;
  final dailyFutures = dailySources
      .map(
        (p) => service
            .getDailySongs(p)
            .then((list) => list.take(8).toList())
            .catchError((_) => <SongItem>[]),
      )
      .toList();

  final allPlaylists = await Future.wait(recFutures);
  final allDaily = await Future.wait(dailyFutures);

  return ListenNowData(
    personalizedPlaylists: _interleaveLists(allPlaylists),
    dailySongs: spread(allDaily),
  );
});

final topListsProvider = FutureProvider<List<PlaylistItem>>((ref) async {
  final aggregationMode =
      ref.watch(settingsProvider.select((s) => s.aggregationMode));
  final activePlatform = ref.watch(effectivePlatformProvider);
  final service = MusicPlatformService.instance;

  if (!aggregationMode) {
    return service.getTopLists(activePlatform);
  }

  final perPlatform = await Future.wait(
    MusicPlatform.values.map(
      (p) => service.getTopLists(p).catchError((_) => <PlaylistItem>[]),
    ),
  );
  return _interleaveLists(perPlatform);
});

final playlistDetailProvider =
    FutureProvider.family<PlaylistDetailResult, MediaTarget>(
        (ref, target) async {
  ref.watch(authProvider.select((a) => a.versionForTarget(target)));
  return MusicPlatformService.instance.getPlaylistDetail(target);
});

final albumDetailProvider =
    FutureProvider.family<AlbumDetailResult, MediaTarget>((ref, target) async {
  return MusicPlatformService.instance.getAlbumDetail(target);
});

final artistDetailProvider =
    FutureProvider.family<ArtistDetailResult, MediaTarget>((ref, target) async {
  return MusicPlatformService.instance.getArtistDetail(target);
});

final cloudDriveByPlatformProvider =
    FutureProvider.family<CloudDriveData, MusicPlatform>((ref, platform) async {
  if (platform == MusicPlatform.qq) {
    return const CloudDriveData(platform: MusicPlatform.qq);
  }
  final session = ref.watch(
    authProvider.select((a) => a.sessionFor(platform)),
  );
  if (session == null) return CloudDriveData(platform: platform);
  return MusicPlatformService.instance.getCloudSongs(platform);
});

final cloudDriveProvider = FutureProvider<CloudDriveData>((ref) async {
  final activePlatform = ref.watch(effectivePlatformProvider);
  final targetPlatform = activePlatform == MusicPlatform.kugou
      ? MusicPlatform.kugou
      : MusicPlatform.netease;
  return ref.watch(cloudDriveByPlatformProvider(targetPlatform).future);
});

final platformHotSearchProvider =
    FutureProvider.family<List<HotSearchItem>, MusicPlatform>(
        (ref, platform) async {
  return MusicPlatformService.instance.getHotSearches(platform);
});

final hotSearchProvider =
    FutureProvider<Map<MusicPlatform, List<HotSearchItem>>>((ref) async {
  final aggregationMode =
      ref.watch(settingsProvider.select((s) => s.aggregationMode));
  final activePlatform = ref.watch(effectivePlatformProvider);

  final platforms = aggregationMode
      ? MusicPlatform.values
      : <MusicPlatform>[activePlatform];

  final lists = await Future.wait(
    platforms.map(
      (p) => ref
          .watch(platformHotSearchProvider(p).future)
          .catchError((_) => <HotSearchItem>[]),
    ),
  );
  final out = <MusicPlatform, List<HotSearchItem>>{};
  for (var i = 0; i < platforms.length; i++) {
    out[platforms[i]] = lists[i];
  }
  return out;
});

class SearchResults {
  final List<SongItem> songs;
  final List<PlaylistItem> playlists;
  final List<ArtistItem> artists;
  final List<AlbumItem> albums;
  final Map<MusicPlatform, SearchBundle> byPlatform;

  const SearchResults({
    this.songs = const [],
    this.playlists = const [],
    this.artists = const [],
    this.albums = const [],
    this.byPlatform = const {},
  });

  SearchResults filteredBy(MusicPlatform? platform) {
    if (platform == null) return this;
    if (byPlatform.isNotEmpty) {
      final bundle = byPlatform[platform];
      if (bundle == null) return const SearchResults();
      return SearchResults(
        songs: bundle.songs,
        playlists: bundle.playlists,
        artists: bundle.artists,
        albums: bundle.albums,
        byPlatform: byPlatform,
      );
    }
    return SearchResults(
      songs: songs.where((s) => s.platform == platform).toList(),
      playlists: playlists.where((p) => p.platform == platform).toList(),
      artists: artists.where((a) => a.platform == platform).toList(),
      albums: albums.where((a) => a.platform == platform).toList(),
      byPlatform: byPlatform,
    );
  }
}

final searchResultsProvider =
    FutureProvider.family<SearchResults, String>((ref, query) async {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return const SearchResults();

  final aggregationMode =
      ref.watch(settingsProvider.select((s) => s.aggregationMode));
  final activePlatform = ref.watch(effectivePlatformProvider);
  final service = MusicPlatformService.instance;

  final platformsToSearch = aggregationMode
      ? MusicPlatform.values
      : <MusicPlatform>[activePlatform];

  final bundles = await Future.wait(
    platformsToSearch.map((p) => service.searchPlatform(p, trimmed)),
  );

  final byPlatform = <MusicPlatform, SearchBundle>{};
  for (var i = 0; i < platformsToSearch.length; i++) {
    byPlatform[platformsToSearch[i]] = bundles[i];
  }

  return SearchResults(
    songs: _interleaveLists(bundles.map((b) => b.songs).toList()),
    playlists: _interleaveLists(bundles.map((b) => b.playlists).toList()),
    artists: _interleaveLists(bundles.map((b) => b.artists).toList()),
    albums: _interleaveLists(bundles.map((b) => b.albums).toList()),
    byPlatform: byPlatform,
  );
});
