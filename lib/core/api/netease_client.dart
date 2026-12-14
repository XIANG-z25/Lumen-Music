import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/music_models.dart';
import '../crypto/netease_crypto.dart';
import '../system/app_paths.dart';

enum QrLoginState {
  expired(800),
  waitingScan(801),
  waitingConfirm(802),
  success(803);

  final int code;
  const QrLoginState(this.code);

  static QrLoginState fromCode(int code) {
    return QrLoginState.values.firstWhere(
      (e) => e.code == code,
      orElse: () => QrLoginState.waitingScan,
    );
  }
}

class QrCheckResult {
  final QrLoginState state;
  final String message;
  final String? nickname;
  final String? avatarUrl;

  const QrCheckResult({
    required this.state,
    required this.message,
    this.nickname,
    this.avatarUrl,
  });
}

class PlaylistDetailResult {
  final PlaylistItem playlist;
  final List<SongItem> tracks;

  const PlaylistDetailResult({
    required this.playlist,
    required this.tracks,
  });
}

class AlbumDetailResult {
  final AlbumItem album;
  final List<SongItem> tracks;

  const AlbumDetailResult({
    required this.album,
    required this.tracks,
  });
}

class ArtistDetailResult {
  final ArtistItem artist;
  final List<SongItem> hotSongs;
  final List<AlbumItem> albums;
  final List<ArtistIntroSection> introductions;

  const ArtistDetailResult({
    required this.artist,
    required this.hotSongs,
    required this.albums,
    this.introductions = const [],
  });
}

class LyricResult {
  final List<LyricLine> lines;
  final bool isPureMusic;

  const LyricResult({
    required this.lines,
    this.isPureMusic = false,
  });
}

class _SafeCookieStorage implements Storage {
  static const String _prefix = 'netease_cookie_';
  final Map<String, String> _memoryFallback = {};
  SharedPreferences? _prefs;
  File? _cookieFile;
  Map<String, String> _fileCache = {};

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {
    if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
      try {
        final dir = await AppPaths.getDataDir();
        if (dir != null) {
          final file = File(AppPaths.join(dir.path, 'cookies.json'));
          if (await file.exists()) {
            final raw = await file.readAsString();
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) {
              _fileCache = decoded.map(
                (k, v) => MapEntry(k, v.toString()),
              );
            }
          } else {
            await file.writeAsString('{}');
          }
          _cookieFile = file;
          return;
        }
      } catch (_) {
        _cookieFile = null;
      }
    }
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      _prefs = null;
    }
  }

  Future<void> _flushFile() async {
    if (_cookieFile == null) return;
    try {
      await _cookieFile!.writeAsString(jsonEncode(_fileCache));
    } catch (_) {}
  }

  @override
  Future<String?> read(String key) async {
    if (_cookieFile != null) return _fileCache[key];
    if (_prefs != null) return _prefs!.getString('$_prefix$key');
    return _memoryFallback[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (_cookieFile != null) {
      _fileCache[key] = value;
      await _flushFile();
      return;
    }
    if (_prefs != null) {
      await _prefs!.setString('$_prefix$key', value);
    } else {
      _memoryFallback[key] = value;
    }
  }

  @override
  Future<void> delete(String key) async {
    if (_cookieFile != null) {
      _fileCache.remove(key);
      await _flushFile();
      return;
    }
    if (_prefs != null) {
      await _prefs!.remove('$_prefix$key');
    } else {
      _memoryFallback.remove(key);
    }
  }

  @override
  Future<void> deleteAll(List<String> keys) async {
    if (_cookieFile != null) {
      for (final k in keys) {
        _fileCache.remove(k);
      }
      await _flushFile();
      return;
    }
    if (_prefs != null) {
      for (final k in keys) {
        await _prefs!.remove('$_prefix$k');
      }
    } else {
      _memoryFallback.clear();
    }
  }
}

class NeteaseClient {
  NeteaseClient._();
  static final NeteaseClient instance = NeteaseClient._();

  static const String _baseUrl = 'https://music.163.com';

  late final Dio _dio;
  late final PersistCookieJar _cookieJar;
  Future<void>? _initFuture;
  bool _loggedIn = false;

  bool get isLoggedIn => _loggedIn;

  Future<void> init() {
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    _cookieJar = PersistCookieJar(storage: _SafeCookieStorage());
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
          'Referer': 'https://music.163.com/',
          'Origin': 'https://music.163.com',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        responseType: ResponseType.plain,
      ),
    );
    _dio.interceptors.add(CookieManager(_cookieJar));
    await _ensureBaseCookies();
  }

  Future<void> _ensureBaseCookies() async {
    final uri = Uri.parse(_baseUrl);
    final existing = await _cookieJar.loadForRequest(uri);
    final names = existing.map((c) => c.name).toSet();
    _loggedIn = existing.any((c) => c.name == 'MUSIC_U' && c.value.isNotEmpty);
    final toSave = <Cookie>[];
    if (!names.contains('os')) {
      toSave.add(Cookie('os', 'pc')..domain = '.music.163.com');
    }
    if (!names.contains('appver')) {
      toSave.add(Cookie('appver', '3.0.18.203152')..domain = '.music.163.com');
    }
    if (toSave.isNotEmpty) {
      await _cookieJar.saveFromResponse(uri, toSave);
    }
  }

  Future<String> _getCsrfToken() async {
    final cookies = await _cookieJar.loadForRequest(Uri.parse(_baseUrl));
    for (final c in cookies) {
      if (c.name == '__csrf') return c.value;
    }
    return '';
  }

  Future<Map<String, dynamic>> _weapiPost(
    String path,
    Map<String, dynamic> data,
  ) async {
    await init();
    final csrf = await _getCsrfToken();
    final payload = <String, dynamic>{
      ...data,
      if (csrf.isNotEmpty) 'csrf_token': csrf,
    };
    final encrypted = NeteaseCrypto.weapi(payload);
    final response = await _dio.post<String>(
      '$path?csrf_token=$csrf',
      data: encrypted,
    );
    final raw = response.data ?? '{}';
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    return {};
  }

  // ---------------------------------------------------------------------------
  // Authentication
  // ---------------------------------------------------------------------------

  Future<String> getQrKey() async {
    final res = await _weapiPost('/weapi/login/qrcode/unikey', {'type': 1});
    return res['unikey']?.toString() ?? '';
  }

  String getQrUrl(String unikey) =>
      'https://music.163.com/login?codekey=$unikey';

  Future<QrCheckResult> checkQrStatus(String unikey) async {
    final res = await _weapiPost('/weapi/login/qrcode/client/login', {
      'key': unikey,
      'type': 1,
    });
    final code = (res['code'] as num?)?.toInt() ?? 801;
    return QrCheckResult(
      state: QrLoginState.fromCode(code),
      message: res['message']?.toString() ?? '',
      nickname: res['nickname']?.toString(),
      avatarUrl: res['avatarUrl']?.toString(),
    );
  }

  Future<UserProfile?> loginWithCookie(String musicU) async {
    await init();
    final trimmed = musicU.trim();
    if (trimmed.isEmpty) return null;
    final cleanValue = trimmed.startsWith('MUSIC_U=')
        ? trimmed.substring('MUSIC_U='.length).split(';').first
        : trimmed;

    await _cookieJar.saveFromResponse(Uri.parse(_baseUrl), [
      Cookie('MUSIC_U', cleanValue)
        ..domain = '.music.163.com'
        ..path = '/',
    ]);
    return getAccount();
  }

  Future<UserProfile?> getAccount() async {
    final res = await _weapiPost('/weapi/nuser/account/get', {});
    final profile = res['profile'];
    if (profile is Map<String, dynamic>) {
      _loggedIn = true;
      return UserProfile.fromJson(profile);
    }
    _loggedIn = false;
    return null;
  }

  Future<void> logout() async {
    await init();
    try {
      await _weapiPost('/weapi/logout', {});
    } catch (_) {}
    await _cookieJar.deleteAll();
    _loggedIn = false;
    await _ensureBaseCookies();
  }

  // ---------------------------------------------------------------------------
  // Discovery / Listen Now / Browse
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getPersonalizedPlaylists({int limit = 12}) async {
    final res = await _weapiPost('/weapi/personalized/playlist', {
      'limit': limit,
      'total': true,
      'n': 1000,
    });
    final list = res['result'] as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistItem.fromJson)
        .toList();
  }

  Future<List<SongItem>> getDailyRecommendSongs() async {
    final res = await _weapiPost('/weapi/v3/discovery/recommend/songs', {});
    final data = res['data'] as Map<String, dynamic>?;
    final dailySongs = data?['dailySongs'] as List<dynamic>? ?? const [];
    return dailySongs
        .whereType<Map<String, dynamic>>()
        .map(SongItem.fromJson)
        .toList();
  }

  Future<List<SongItem>> getPersonalizedNewSongs({int limit = 12}) async {
    final res = await _weapiPost('/weapi/personalized/newsong', {
      'type': 'recommend',
      'limit': limit,
    });
    final list = res['result'] as List<dynamic>? ?? const [];
    return list.whereType<Map<String, dynamic>>().map((item) {
      final songMap = item['song'] as Map<String, dynamic>? ?? item;
      return SongItem.fromJson(songMap);
    }).toList();
  }

  Future<List<PlaylistItem>> getTopLists() async {
    final res = await _weapiPost('/weapi/toplist', {});
    final list = res['list'] as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistItem.fromJson)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Library & Playlists
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getUserPlaylists(int uid) async {
    final res = await _weapiPost('/weapi/user/playlist', {
      'uid': uid,
      'limit': 100,
      'offset': 0,
      'includeVideo': true,
    });
    final list = res['playlist'] as List<dynamic>? ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PlaylistItem.fromJson)
        .toList();
  }

  Future<PlaylistDetailResult> getPlaylistDetail(int playlistId) async {
    final res = await _weapiPost('/weapi/v6/playlist/detail', {
      'id': playlistId,
      'n': 100000,
      's': 8,
    });
    final playlistJson = res['playlist'] as Map<String, dynamic>? ?? {};
    final playlist = PlaylistItem.fromJson(playlistJson);

    final trackIdsRaw = playlistJson['trackIds'] as List<dynamic>? ?? const [];
    final allIds = trackIdsRaw
        .whereType<Map<String, dynamic>>()
        .map((e) => (e['id'] as num?)?.toInt())
        .whereType<int>()
        .toList();

    List<SongItem> tracks = [];
    if (allIds.isNotEmpty) {
      tracks = await getSongsDetail(allIds);
    } else {
      final rawTracks = playlistJson['tracks'] as List<dynamic>? ?? const [];
      tracks = rawTracks
          .whereType<Map<String, dynamic>>()
          .map(SongItem.fromJson)
          .toList();
    }

    return PlaylistDetailResult(playlist: playlist, tracks: tracks);
  }

  Future<List<AlbumItem>> getSubscribedAlbums() async {
    final albums = <AlbumItem>[];
    var offset = 0;
    const limit = 100;
    for (var page = 0; page < 10; page++) {
      final res = await _weapiPost('/weapi/album/sublist', {
        'limit': limit,
        'offset': offset,
        'total': true,
      });
      final list = res['data'] as List<dynamic>? ?? const [];
      albums.addAll(
        list.whereType<Map<String, dynamic>>().map(AlbumItem.fromJson),
      );
      if (res['hasMore'] != true || list.isEmpty) {
        break;
      }
      offset += list.length;
    }
    return albums;
  }

  Future<AlbumDetailResult> getAlbumDetail(int albumId) async {
    final res = await _weapiPost('/weapi/v1/album/$albumId', {});
    final albumJson = res['album'] as Map<String, dynamic>? ?? {};
    final album = AlbumItem.fromJson(albumJson);
    final rawSongs = res['songs'] as List<dynamic>? ?? const [];
    final tracks = rawSongs
        .whereType<Map<String, dynamic>>()
        .map(SongItem.fromJson)
        .toList();
    return AlbumDetailResult(album: album, tracks: tracks);
  }

  Future<ArtistDetailResult> getArtistDetail(int artistId) async {
    final results = await Future.wait([
      _weapiPost('/weapi/v1/artist/$artistId', {}),
      _weapiPost('/weapi/artist/introduction', {'id': artistId})
          .catchError((_) => <String, dynamic>{}),
      _weapiPost('/weapi/artist/albums/$artistId', {
        'limit': 30,
        'offset': 0,
        'total': true,
      }).catchError((_) => <String, dynamic>{}),
    ]);

    final artistRes = results[0];
    final introRes = results[1];
    final albumsRes = results[2];

    final artistMap = artistRes['artist'] as Map<String, dynamic>? ?? {};
    final parsedArtist = ArtistItem.fromJson(artistMap);
    final introBrief = (introRes['briefDesc']?.toString() ?? '').trim();
    final mergedBrief = introBrief.length > parsedArtist.briefDesc.length
        ? introBrief
        : parsedArtist.briefDesc;

    final artist = ArtistItem(
      id: parsedArtist.id > 0 ? parsedArtist.id : artistId,
      name: parsedArtist.name,
      picUrl: parsedArtist.picUrl,
      briefDesc: mergedBrief,
      alias: parsedArtist.alias,
      musicSize: parsedArtist.musicSize,
      albumSize: parsedArtist.albumSize,
    );

    final hotSongs = (artistRes['hotSongs'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SongItem.fromJson)
        .toList();

    final albums = (albumsRes['hotAlbums'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AlbumItem.fromJson)
        .toList();

    final introductions =
        (introRes['introduction'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((sec) => ArtistIntroSection(
                  title: (sec['ti']?.toString() ?? '').trim(),
                  text: (sec['txt']?.toString() ?? '').trim(),
                ))
            .where((sec) => sec.title.isNotEmpty || sec.text.isNotEmpty)
            .toList();

    return ArtistDetailResult(
      artist: artist,
      hotSongs: hotSongs,
      albums: albums,
      introductions: introductions,
    );
  }

  Future<List<SongItem>> getSongsDetail(List<int> ids) async {
    if (ids.isEmpty) return [];
    const chunkSize = 250;
    final chunks = <List<int>>[];
    for (var i = 0; i < ids.length; i += chunkSize) {
      chunks.add(ids.sublist(i, (i + chunkSize).clamp(0, ids.length)));
    }
    final result = <SongItem>[];
    for (var i = 0; i < chunks.length; i += 3) {
      final batch = chunks.sublist(i, (i + 3).clamp(0, chunks.length));
      final batchResults = await Future.wait(
        batch.map((chunk) async {
          final res = await _weapiPost('/weapi/v3/song/detail', {
            'c': jsonEncode(chunk.map((id) => {'id': id}).toList()),
          });
          final songs = res['songs'] as List<dynamic>? ?? const [];
          return songs
              .whereType<Map<String, dynamic>>()
              .map(SongItem.fromJson)
              .toList();
        }),
      );
      for (final part in batchResults) {
        result.addAll(part);
      }
    }
    return result;
  }

  Future<Set<int>> getLikedSongIds(int uid) async {
    final res = await _weapiPost('/weapi/song/like/get', {'uid': uid});
    final ids = res['ids'] as List<dynamic>? ?? const [];
    return ids.whereType<num>().map((e) => e.toInt()).toSet();
  }

  Future<({bool ok, String? error})> likeSong(
    int songId, {
    required bool like,
    int? favoritePlaylistId,
  }) async {
    try {
      final res = await _weapiPost('/weapi/song/like', {
        'trackId': songId,
        'like': like,
      });
      if ((res['code'] as num?)?.toInt() == 200) {
        return (ok: true, error: null);
      }
    } catch (_) {}

    try {
      final res = await _weapiPost('/weapi/radio/like', {
        'trackId': songId,
        'like': like,
        'alg': 'itembased',
        'time': 25,
      });
      if ((res['code'] as num?)?.toInt() == 200) {
        return (ok: true, error: null);
      }
    } catch (_) {}

    if (favoritePlaylistId != null && favoritePlaylistId > 0) {
      return manipulatePlaylistTracks(
        playlistId: favoritePlaylistId,
        songIds: [songId],
        add: like,
      );
    }
    return (ok: false, error: '喜欢操作失败，请检查登录状态');
  }

  Future<({bool ok, String? error})> manipulatePlaylistTracks({
    required int playlistId,
    required List<int> songIds,
    required bool add,
  }) async {
    if (songIds.isEmpty) return (ok: false, error: '歌曲 ID 为空');
    try {
      final res = await _weapiPost('/weapi/playlist/manipulate/tracks', {
        'op': add ? 'add' : 'del',
        'pid': playlistId,
        'trackIds': jsonEncode(songIds),
        'imme': 'true',
      });
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code == 200) {
        return (ok: true, error: null);
      }
      if (code == 502 && add) {
        return (ok: true, error: '歌单中已包含该歌曲');
      }
      final msg = res['message']?.toString() ?? res['msg']?.toString();
      return (ok: false, error: msg?.isNotEmpty == true ? msg : '操作失败 ($code)');
    } catch (e) {
      return (ok: false, error: '网络请求失败: $e');
    }
  }

  Future<({bool ok, PlaylistItem? playlist, String? error})> createPlaylist(
    String name, {
    bool privacy = false,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return (ok: false, playlist: null, error: '歌单名称不能为空');
    }
    try {
      final res = await _weapiPost('/weapi/playlist/create', {
        'name': trimmed,
        'privacy': privacy ? 10 : 0,
        'type': 'NORMAL',
      });
      final code = (res['code'] as num?)?.toInt() ?? 0;
      if (code == 200 && res['playlist'] is Map<String, dynamic>) {
        return (
          ok: true,
          playlist: PlaylistItem.fromJson(res['playlist'] as Map<String, dynamic>),
          error: null,
        );
      }
      final msg = res['message']?.toString() ?? res['msg']?.toString();
      return (
        ok: false,
        playlist: null,
        error: msg?.isNotEmpty == true ? msg : '创建歌单失败 ($code)',
      );
    } catch (e) {
      return (ok: false, playlist: null, error: '创建歌单异常: $e');
    }
  }

  Future<List<SongItem>> getRecentSongs({int limit = 100}) async {
    try {
      final res = await _weapiPost('/weapi/record/recent/song', {
        'limit': limit,
      });
      final data = res['data'] as Map<String, dynamic>?;
      final list = data?['list'] as List<dynamic>? ?? const [];
      final songs = <SongItem>[];
      for (final entry in list) {
        if (entry is Map<String, dynamic> &&
            entry['data'] is Map<String, dynamic>) {
          songs.add(SongItem.fromJson(entry['data'] as Map<String, dynamic>));
        }
      }
      return songs;
    } catch (_) {
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Cloud Drive (我的云盘)
  // ---------------------------------------------------------------------------

  Future<CloudDriveData> getCloudSongs({int pageSize = 200}) async {
    final allItems = <CloudSongItem>[];
    var offset = 0;
    var count = 0;
    var usedBytes = 0;
    var maxBytes = 0;

    int parseBytes(dynamic raw) {
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      if (raw is String) return int.tryParse(raw.trim()) ?? 0;
      return 0;
    }

    while (offset < 5000) {
      final res = await _weapiPost('/weapi/v1/cloud/get', {
        'limit': pageSize,
        'offset': offset,
      });
      final code = (res['code'] as num?)?.toInt() ?? -1;
      if (code != 200 && offset == 0) {
        final msg = res['message']?.toString() ?? res['msg']?.toString();
        throw Exception(
          msg?.isNotEmpty == true ? msg : '获取云盘歌曲失败 ($code)',
        );
      }

      if (offset == 0) {
        count = parseBytes(res['count']);
        usedBytes = parseBytes(res['size']);
        maxBytes = parseBytes(res['maxSize']);
      }

      final data = res['data'] as List<dynamic>? ?? const [];
      if (data.isEmpty) break;

      for (final raw in data) {
        if (raw is Map<String, dynamic>) {
          final parsed = CloudSongItem.fromJson(raw);
          if (parsed.song.id > 0) {
            allItems.add(parsed);
          }
        }
      }

      final hasMore = res['hasMore'] == true;
      offset += data.length;
      if (!hasMore || (count > 0 && allItems.length >= count)) {
        break;
      }
    }

    return CloudDriveData(
      count: count > 0 ? count : allItems.length,
      usedSizeBytes: usedBytes,
      maxSizeBytes: maxBytes,
      items: allItems,
    );
  }

  Future<({bool ok, String? error})> deleteCloudSongs(List<int> songIds) async {
    if (songIds.isEmpty) {
      return (ok: false, error: '未选择要移除的云盘歌曲');
    }
    try {
      final res = await _weapiPost('/weapi/cloud/del', {
        'songIds': songIds,
      });
      final code = (res['code'] as num?)?.toInt() ?? -1;
      if (code == 200) {
        return (ok: true, error: null);
      }
      final msg = res['message']?.toString() ?? res['msg']?.toString();
      return (
        ok: false,
        error: msg?.isNotEmpty == true ? msg : '删除云盘歌曲失败 ($code)',
      );
    } catch (e) {
      return (ok: false, error: '删除云盘歌曲异常: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<List<SongItem>> searchSongs(String keywords, {int limit = 30}) async {
    if (keywords.trim().isEmpty) return [];
    var res = await _weapiPost('/weapi/cloudsearch/get/web', {
      's': keywords.trim(),
      'type': 1,
      'limit': limit,
      'offset': 0,
      'total': true,
    });
    var result = res['result'] as Map<String, dynamic>?;
    var rawSongs = result?['songs'] as List<dynamic>? ?? const [];
    var songs = <SongItem>[];
    if (rawSongs.isEmpty) {
      res = await _weapiPost('/weapi/search/get', {
        's': keywords.trim(),
        'type': 1,
        'limit': limit,
        'offset': 0,
      });
      result = res['result'] as Map<String, dynamic>?;
      rawSongs = result?['songs'] as List<dynamic>? ?? const [];
      final ids = rawSongs
          .whereType<Map<String, dynamic>>()
          .map((e) => (e['id'] as num?)?.toInt())
          .whereType<int>()
          .toList();
      if (ids.isNotEmpty) {
        songs = await getSongsDetail(ids);
      }
    } else {
      songs = rawSongs
          .whereType<Map<String, dynamic>>()
          .map(SongItem.fromJson)
          .toList();
    }
    return songs;
  }

  Future<List<PlaylistItem>> searchPlaylists(
    String keywords, {
    int limit = 16,
  }) async {
    if (keywords.trim().isEmpty) return [];
    var res = await _weapiPost('/weapi/cloudsearch/get/web', {
      's': keywords.trim(),
      'type': 1000,
      'limit': limit,
      'offset': 0,
      'total': true,
    });
    var result = res['result'] as Map<String, dynamic>?;
    var playlists = (result?['playlists'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PlaylistItem.fromJson)
        .toList();
    if (playlists.isEmpty || playlists.every((p) => p.coverImgUrl.isEmpty)) {
      res = await _weapiPost('/weapi/search/get', {
        's': keywords.trim(),
        'type': 1000,
        'limit': limit,
        'offset': 0,
      });
      result = res['result'] as Map<String, dynamic>?;
      playlists = (result?['playlists'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PlaylistItem.fromJson)
          .toList();
    }
    return playlists;
  }

  Future<List<ArtistItem>> searchArtists(
    String keywords, {
    int limit = 15,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    for (final path in ['/weapi/search/get', '/weapi/cloudsearch/get/web']) {
      try {
        final res = await _weapiPost(path, {
          's': trimmed,
          'type': 100,
          'limit': limit,
          'offset': 0,
          'total': true,
        });
        final result = res['result'] as Map<String, dynamic>?;
        final list = (result?['artists'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ArtistItem.fromJson)
            .where((a) => a.id > 0)
            .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }
    return [];
  }

  Future<List<AlbumItem>> searchAlbums(
    String keywords, {
    int limit = 16,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    for (final path in ['/weapi/search/get', '/weapi/cloudsearch/get/web']) {
      try {
        final res = await _weapiPost(path, {
          's': trimmed,
          'type': 10,
          'limit': limit,
          'offset': 0,
          'total': true,
        });
        final result = res['result'] as Map<String, dynamic>?;
        final list = (result?['albums'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AlbumItem.fromJson)
            .where((a) => a.id > 0)
            .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }
    return [];
  }

  Future<List<HotSearchItem>> getHotSearches() async {
    final out = <HotSearchItem>[];
    final seen = <String>{};

    void addItem(
      String word, {
      String desc = '',
      int score = 0,
      int iconType = 0,
    }) {
      final clean = word.trim();
      if (clean.isEmpty || !seen.add(clean.toLowerCase())) return;
      final badge = switch (iconType) {
        1 => '热',
        2 => '新',
        5 => '飙升',
        _ => '',
      };
      out.add(
        HotSearchItem(
          keyword: clean,
          description: desc.trim(),
          score: score,
          badgeLabel: badge,
          platform: MusicPlatform.netease,
        ),
      );
    }

    try {
      final res = await _weapiPost('/weapi/hotsearchlist/get', {});
      final data = res['data'] as List<dynamic>? ?? const [];
      for (final raw in data) {
        if (raw is! Map) continue;
        addItem(
          (raw['searchWord'] ?? '').toString(),
          desc: (raw['content'] ?? '').toString(),
          score: (raw['score'] as num?)?.toInt() ?? 0,
          iconType: (raw['iconType'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}

    if (out.isEmpty) {
      try {
        final res = await _dio.post(
          '/api/search/hot',
          data: 'type=1111',
          options: Options(contentType: Headers.formUrlEncodedContentType),
        );
        final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
        if (raw is Map) {
          final hots = raw['result']?['hots'] as List<dynamic>? ?? const [];
          for (final item in hots) {
            if (item is Map) {
              addItem(
                (item['first'] ?? '').toString(),
                iconType: (item['iconType'] as num?)?.toInt() ?? 0,
              );
            }
          }
        }
      } catch (_) {}
    }

    return out.take(20).toList();
  }

  // ---------------------------------------------------------------------------
  // Playback URL & Lyrics
  // ---------------------------------------------------------------------------

  Future<SongUrlInfo?> getSongUrlInfo(
    int songId, {
    AudioQuality quality = AudioQuality.lossless,
  }) async {
    final fallbackOrder = switch (quality) {
      AudioQuality.hires => [
          AudioQuality.hires,
          AudioQuality.lossless,
          AudioQuality.exhigh,
          AudioQuality.standard,
        ],
      AudioQuality.lossless => [
          AudioQuality.lossless,
          AudioQuality.exhigh,
          AudioQuality.standard,
        ],
      AudioQuality.exhigh => [
          AudioQuality.exhigh,
          AudioQuality.standard,
        ],
      AudioQuality.standard => [AudioQuality.standard],
    };

    for (final q in fallbackOrder) {
      final isLosslessTier =
          q == AudioQuality.lossless || q == AudioQuality.hires;
      final res = await _weapiPost('/weapi/song/enhance/player/url/v1', {
        'ids': '[$songId]',
        'level': q.apiValue,
        'encodeType': isLosslessTier ? 'flac' : 'mp3',
      });
      final data = res['data'] as List<dynamic>? ?? const [];
      if (data.isNotEmpty) {
        final first = data.first as Map<String, dynamic>?;
        final url = first?['url']?.toString();
        if (url != null && url.isNotEmpty) {
          return SongUrlInfo(
            url: url,
            type: first?['type']?.toString() ?? (isLosslessTier ? 'flac' : 'mp3'),
            bitrate: (first?['br'] as num?)?.toInt() ?? 0,
            sampleRate: (first?['sr'] as num?)?.toInt() ?? 44100,
            level: first?['level']?.toString() ?? q.apiValue,
          );
        }
      }
    }

    // Fallback to classic /weapi/song/enhance/player/url
    final fallbackRes = await _weapiPost('/weapi/song/enhance/player/url', {
      'ids': '[$songId]',
      'br': 320000,
    });
    final fallbackData = fallbackRes['data'] as List<dynamic>? ?? const [];
    if (fallbackData.isNotEmpty) {
      final first = fallbackData.first as Map<String, dynamic>?;
      final url = first?['url']?.toString();
      if (url != null && url.isNotEmpty) {
        return SongUrlInfo(
          url: url,
          type: first?['type']?.toString() ?? 'mp3',
          bitrate: (first?['br'] as num?)?.toInt() ?? 320000,
          sampleRate: (first?['sr'] as num?)?.toInt() ?? 44100,
          level: 'exhigh',
        );
      }
    }
    return null;
  }

  Future<String?> getSongUrl(
    int songId, {
    AudioQuality quality = AudioQuality.lossless,
  }) async {
    final info = await getSongUrlInfo(songId, quality: quality);
    return info?.url;
  }

  Future<LyricResult> getLyric(int songId) async {
    final res = await _weapiPost('/weapi/song/lyric', {
      'id': songId,
      'lv': -1,
      'kv': -1,
      'tv': -1,
    });
    final pureMusic = res['pureMusic'] == true;
    final lrc = (res['lrc'] as Map<String, dynamic>?)?['lyric']?.toString() ?? '';
    final tlyric =
        (res['tlyric'] as Map<String, dynamic>?)?['lyric']?.toString();
    if (lrc.isEmpty) {
      return LyricResult(lines: const [], isPureMusic: pureMusic);
    }
    return LyricResult(
      lines: LyricLine.parseLrc(lrc, tlyric: tlyric),
      isPureMusic: pureMusic,
    );
  }
}
