import '../../models/music_models.dart';
import 'kugou_client.dart';
import 'netease_client.dart';
import 'qq_music_client.dart';

class SearchBundle {
  final List<SongItem> songs;
  final List<PlaylistItem> playlists;
  final List<AlbumItem> albums;
  final List<ArtistItem> artists;

  const SearchBundle({
    this.songs = const [],
    this.playlists = const [],
    this.albums = const [],
    this.artists = const [],
  });
}

/// Unified multi-platform music dispatcher for NetEase (`W`), QQ (`Q`), and Kugou (`K`).
class MusicPlatformService {
  MusicPlatformService._internal();

  static final MusicPlatformService instance = MusicPlatformService._internal();

  final NeteaseClient netease = NeteaseClient.instance;
  final QQMusicClient qq = QQMusicClient.instance;
  final KugouClient kugou = KugouClient.instance;

  bool isPlatformLoggedIn(MusicPlatform platform) => switch (platform) {
        MusicPlatform.netease => netease.isLoggedIn,
        MusicPlatform.qq => qq.isLoggedIn,
        MusicPlatform.kugou => kugou.isLoggedIn,
      };

  Future<List<PlaylistItem>> getRecommendPlaylists(
    MusicPlatform platform, {
    int limit = 15,
  }) =>
      switch (platform) {
        MusicPlatform.netease => netease.getPersonalizedPlaylists(limit: limit),
        MusicPlatform.qq => qq.getRecommendPlaylists(limit: limit),
        MusicPlatform.kugou => kugou.getRecommendPlaylists(limit: limit),
      };

  Future<List<SongItem>> getDailySongs(MusicPlatform platform) =>
      switch (platform) {
        MusicPlatform.netease => netease.getDailyRecommendSongs(),
        MusicPlatform.qq => qq.getDailyRecommendSongs(),
        MusicPlatform.kugou => kugou.getDailyRecommendSongs(),
      };

  Future<List<PlaylistItem>> getTopLists(MusicPlatform platform) =>
      switch (platform) {
        MusicPlatform.netease => netease.getTopLists(),
        MusicPlatform.qq => qq.getTopLists(),
        MusicPlatform.kugou => kugou.getTopLists(),
      };

  Future<PlaylistDetailResult> getPlaylistDetail(MediaTarget target) =>
      switch (target.platform) {
        MusicPlatform.netease => netease.getPlaylistDetail(target.id),
        MusicPlatform.qq => qq.getPlaylistDetail(target),
        MusicPlatform.kugou => kugou.getPlaylistDetail(target),
      };

  Future<AlbumDetailResult> getAlbumDetail(MediaTarget target) =>
      switch (target.platform) {
        MusicPlatform.netease => netease.getAlbumDetail(target.id),
        MusicPlatform.qq => qq.getAlbumDetail(target),
        MusicPlatform.kugou => kugou.getAlbumDetail(target),
      };

  Future<ArtistDetailResult> getArtistDetail(MediaTarget target) =>
      switch (target.platform) {
        MusicPlatform.netease => netease.getArtistDetail(target.id),
        MusicPlatform.qq => qq.getArtistDetail(target),
        MusicPlatform.kugou => kugou.getArtistDetail(target),
      };

  Future<SearchBundle> searchPlatform(
    MusicPlatform platform,
    String query,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const SearchBundle();
    switch (platform) {
      case MusicPlatform.netease:
        final results = await Future.wait([
          netease.searchSongs(trimmed, limit: 25).catchError((_) => <SongItem>[]),
          netease.searchPlaylists(trimmed, limit: 12).catchError((_) => <PlaylistItem>[]),
          netease.searchAlbums(trimmed, limit: 12).catchError((_) => <AlbumItem>[]),
          netease.searchArtists(trimmed, limit: 10).catchError((_) => <ArtistItem>[]),
        ]);
        return SearchBundle(
          songs: results[0] as List<SongItem>,
          playlists: results[1] as List<PlaylistItem>,
          albums: results[2] as List<AlbumItem>,
          artists: results[3] as List<ArtistItem>,
        );
      case MusicPlatform.qq:
        final results = await Future.wait([
          qq.searchSongs(trimmed, limit: 25).catchError((_) => <SongItem>[]),
          qq.searchPlaylists(trimmed, limit: 12).catchError((_) => <PlaylistItem>[]),
          qq.searchAlbums(trimmed, limit: 12).catchError((_) => <AlbumItem>[]),
          qq.searchArtists(trimmed, limit: 10).catchError((_) => <ArtistItem>[]),
        ]);
        return SearchBundle(
          songs: results[0] as List<SongItem>,
          playlists: results[1] as List<PlaylistItem>,
          albums: results[2] as List<AlbumItem>,
          artists: results[3] as List<ArtistItem>,
        );
      case MusicPlatform.kugou:
        final results = await Future.wait([
          kugou.searchSongs(trimmed, limit: 25).catchError((_) => <SongItem>[]),
          kugou.searchPlaylists(trimmed, limit: 12).catchError((_) => <PlaylistItem>[]),
          kugou.searchAlbums(trimmed, limit: 12).catchError((_) => <AlbumItem>[]),
          kugou.searchArtists(trimmed, limit: 10).catchError((_) => <ArtistItem>[]),
        ]);
        return SearchBundle(
          songs: results[0] as List<SongItem>,
          playlists: results[1] as List<PlaylistItem>,
          albums: results[2] as List<AlbumItem>,
          artists: results[3] as List<ArtistItem>,
        );
    }
  }

  Future<List<HotSearchItem>> getHotSearches(MusicPlatform platform) =>
      switch (platform) {
        MusicPlatform.netease => netease.getHotSearches(),
        MusicPlatform.qq => qq.getHotSearches(),
        MusicPlatform.kugou => kugou.getHotSearches(),
      };

  Future<CloudDriveData> getCloudSongs(MusicPlatform platform) =>
      switch (platform) {
        MusicPlatform.netease => netease.getCloudSongs(),
        MusicPlatform.kugou => kugou.getCloudSongs(),
        MusicPlatform.qq => Future.value(
            const CloudDriveData(platform: MusicPlatform.qq),
          ),
      };

  Future<({bool ok, String? error})> deleteCloudSongs(
    MusicPlatform platform,
    List<CloudSongItem> items,
  ) =>
      switch (platform) {
        MusicPlatform.netease => netease.deleteCloudSongs(
            items.map((e) => e.song.id).where((id) => id > 0).toList(),
          ),
        MusicPlatform.kugou => kugou.deleteCloudSongs(items),
        MusicPlatform.qq => Future.value(
            (ok: false, error: 'QQ 音乐微云云盘暂未开放三方接口读取'),
          ),
      };

  Future<List<SongItem>> searchSongs(
    MusicPlatform platform,
    String query, {
    int limit = 20,
  }) =>
      switch (platform) {
        MusicPlatform.netease => netease.searchSongs(query, limit: limit),
        MusicPlatform.qq => qq.searchSongs(query, limit: limit),
        MusicPlatform.kugou => kugou.searchSongs(query, limit: limit),
      };

  Future<List<PlaylistItem>> searchPlaylists(
    MusicPlatform platform,
    String query, {
    int limit = 30,
  }) =>
      switch (platform) {
        MusicPlatform.netease => netease.searchPlaylists(query, limit: limit),
        MusicPlatform.qq => qq.searchPlaylists(query, limit: limit),
        MusicPlatform.kugou => kugou.searchPlaylists(query, limit: limit),
      };

  Future<SongUrlInfo?> getSongUrlInfo(
    SongItem song, {
    AudioQuality quality = AudioQuality.lossless,
  }) =>
      switch (song.platform) {
        MusicPlatform.netease => netease.getSongUrlInfo(song.id, quality: quality),
        MusicPlatform.qq => qq.getSongUrlInfo(song, quality: quality),
        MusicPlatform.kugou => kugou.getSongUrlInfo(song, quality: quality),
      };

  Future<LyricResult> getLyric(SongItem song) => switch (song.platform) {
        MusicPlatform.netease => netease.getLyric(song.id),
        MusicPlatform.qq => qq.getLyric(song),
        MusicPlatform.kugou => kugou.getLyric(song),
      };

  /// Finds the closest equivalent track on [targetPlatform] when adding a
  /// song from platform A into a playlist belonging to platform B.
  Future<SongItem?> findSubstituteSong(
    SongItem source,
    MusicPlatform targetPlatform,
  ) async {
    if (source.platform == targetPlatform) return source;
    final cleanTitle = _normalizeMatchText(source.name);
    final primaryArtist = source.artists.isNotEmpty
        ? _normalizeMatchText(source.artists.first.name)
        : '';
    final query = primaryArtist.isNotEmpty
        ? '${source.name} ${source.artists.first.name}'
        : source.name;

    final candidates = await searchSongs(targetPlatform, query, limit: 12);
    if (candidates.isEmpty && primaryArtist.isNotEmpty) {
      candidates.addAll(await searchSongs(targetPlatform, source.name, limit: 12));
    }
    if (candidates.isEmpty) return null;

    SongItem? best;
    var bestScore = -1;
    for (final candidate in candidates) {
      final cTitle = _normalizeMatchText(candidate.name);
      final cArtist = _normalizeMatchText(candidate.artistNames);
      var score = 0;

      if (cTitle == cleanTitle) {
        score += 100;
      } else if (cTitle.contains(cleanTitle) || cleanTitle.contains(cTitle)) {
        score += 50;
      }

      if (primaryArtist.isNotEmpty) {
        if (cArtist == primaryArtist || cArtist.contains(primaryArtist)) {
          score += 80;
        } else if (source.artists
            .any((a) => cArtist.contains(_normalizeMatchText(a.name)))) {
          score += 55;
        }
      }

      final durDiff = (candidate.duration.inSeconds - source.duration.inSeconds).abs();
      if (source.duration.inSeconds > 0 && durDiff <= 5) {
        score += 25;
      } else if (source.duration.inSeconds > 0 && durDiff <= 15) {
        score += 10;
      }

      final srcIsLive = cleanTitle.contains('live');
      final candIsLive = cTitle.contains('live');
      if (srcIsLive != candIsLive) {
        score -= 20;
      }
      if (!candidate.isVipOnly) {
        score += 5;
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  static String _normalizeMatchText(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'\([^)]*\)|（[^）]*）|\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
