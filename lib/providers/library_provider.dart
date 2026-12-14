import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/netease_client.dart';
import '../models/music_models.dart';
import 'auth_provider.dart';

class ListenNowData {
  final List<PlaylistItem> personalizedPlaylists;
  final List<SongItem> dailySongs;
  final List<SongItem> newSongs;

  const ListenNowData({
    required this.personalizedPlaylists,
    required this.dailySongs,
    required this.newSongs,
  });
}

final listenNowProvider = FutureProvider<ListenNowData>((ref) async {
  final auth = ref.watch(authProvider);
  final client = NeteaseClient.instance;
  final playlistsFuture = client.getPersonalizedPlaylists(limit: 12);
  final newSongsFuture = client.getPersonalizedNewSongs(limit: 12);
  final dailyFuture = auth.isLoggedIn
      ? client.getDailyRecommendSongs().catchError((_) => <SongItem>[])
      : Future.value(<SongItem>[]);

  final results = await Future.wait([
    playlistsFuture,
    dailyFuture,
    newSongsFuture,
  ]);

  return ListenNowData(
    personalizedPlaylists: results[0] as List<PlaylistItem>,
    dailySongs: results[1] as List<SongItem>,
    newSongs: results[2] as List<SongItem>,
  );
});

final topListsProvider = FutureProvider<List<PlaylistItem>>((ref) async {
  return NeteaseClient.instance.getTopLists();
});

final playlistDetailProvider =
    FutureProvider.family<PlaylistDetailResult, int>((ref, playlistId) async {
  ref.watch(authProvider.select((a) => a.playlistVersions[playlistId] ?? 0));
  return NeteaseClient.instance.getPlaylistDetail(playlistId);
});

final albumDetailProvider =
    FutureProvider.family<AlbumDetailResult, int>((ref, albumId) async {
  return NeteaseClient.instance.getAlbumDetail(albumId);
});

final artistDetailProvider =
    FutureProvider.family<ArtistDetailResult, int>((ref, artistId) async {
  return NeteaseClient.instance.getArtistDetail(artistId);
});

final cloudDriveProvider = FutureProvider<CloudDriveData>((ref) async {
  final userId = ref.watch(authProvider.select((a) => a.user?.userId));
  if (userId == null) return const CloudDriveData();
  return NeteaseClient.instance.getCloudSongs();
});

class SearchResults {
  final List<SongItem> songs;
  final List<PlaylistItem> playlists;
  final List<ArtistItem> artists;
  final List<AlbumItem> albums;

  const SearchResults({
    this.songs = const [],
    this.playlists = const [],
    this.artists = const [],
    this.albums = const [],
  });
}

final searchResultsProvider =
    FutureProvider.family<SearchResults, String>((ref, query) async {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return const SearchResults();
  final client = NeteaseClient.instance;
  final results = await Future.wait([
    client.searchSongs(trimmed, limit: 35).catchError((_) => <SongItem>[]),
    client
        .searchPlaylists(trimmed, limit: 12)
        .catchError((_) => <PlaylistItem>[]),
    client.searchArtists(trimmed, limit: 15).catchError((_) => <ArtistItem>[]),
    client.searchAlbums(trimmed, limit: 16).catchError((_) => <AlbumItem>[]),
  ]);
  return SearchResults(
    songs: results[0] as List<SongItem>,
    playlists: results[1] as List<PlaylistItem>,
    artists: results[2] as List<ArtistItem>,
    albums: results[3] as List<AlbumItem>,
  );
});
