import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/music_models.dart';
import '../crypto/kugou_crypto.dart';
import '../system/app_paths.dart';
import 'netease_client.dart';
import 'qq_music_client.dart';

class KugouClient {
  KugouClient._internal() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        validateStatus: (_) => true,
      ),
    );
  }

  static final KugouClient instance = KugouClient._internal();

  late final Dio _dio;
  bool _initialized = false;

  String _guid = _generateGuid();
  String _mid = '';
  String _dfid = '-';
  int _userid = 0;
  String _token = '';
  String _nickname = '';
  String _avatarUrl = '';
  int _vipType = 0;
  int _likedListId = 0;

  static String _generateGuid() {
    final rng = Random.secure();
    String hex(int n) =>
        List.generate(n, (_) => rng.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-9${hex(3)}-${hex(12)}';
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    await _loadSession();
    if (_mid.isEmpty) {
      _mid = kgCalculateMid(_guid);
    }
  }

  bool get isLoggedIn => _userid > 0 && _token.isNotEmpty;
  int get userId => _userid;
  int get likedListId => _likedListId;

  UserProfile? get cachedProfile => isLoggedIn
      ? UserProfile(
          userId: _userid,
          nickname: _nickname.isNotEmpty ? _nickname : '酷狗用户$_userid',
          avatarUrl: _avatarUrl,
          vipType: _vipType,
          platform: MusicPlatform.kugou,
          secondaryId: '$_userid',
        )
      : null;

  Future<File?> _getSessionFile() async {
    if (!(Platform.isWindows || Platform.isAndroid || Platform.isIOS)) {
      return null;
    }
    final dir = await AppPaths.getDataDir();
    if (dir == null) return null;
    return File(AppPaths.join(dir.path, 'kugou_session.json'));
  }

  Future<void> _loadSession() async {
    try {
      String? raw;
      final file = await _getSessionFile();
      if (file != null && await file.exists()) {
        raw = await file.readAsString();
      } else {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString('kugou_session_v1');
      }
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      _guid = (map['guid']?.toString().isNotEmpty ?? false)
          ? map['guid'].toString()
          : _guid;
      _mid = (map['mid']?.toString().isNotEmpty ?? false)
          ? map['mid'].toString()
          : kgCalculateMid(_guid);
      _dfid = (map['dfid']?.toString().isNotEmpty ?? false)
          ? map['dfid'].toString()
          : '-';
      _userid = _asInt(map['userid']);
      _token = map['token']?.toString() ?? '';
      _nickname = map['nickname']?.toString() ?? '';
      _avatarUrl = map['avatarUrl']?.toString() ?? '';
      _vipType = _asInt(map['vipType']);
      _likedListId = _asInt(map['likedListId']);
    } catch (_) {}
  }

  Future<void> _saveSession() async {
    final payload = jsonEncode({
      'guid': _guid,
      'mid': _mid,
      'dfid': _dfid,
      'userid': _userid,
      'token': _token,
      'nickname': _nickname,
      'avatarUrl': _avatarUrl,
      'vipType': _vipType,
      'likedListId': _likedListId,
    });
    try {
      final file = await _getSessionFile();
      if (file != null) {
        await file.writeAsString(payload);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('kugou_session_v1', payload);
    } catch (_) {}
  }

  Future<void> logout() async {
    await ensureInitialized();
    _userid = 0;
    _token = '';
    _nickname = '';
    _avatarUrl = '';
    _vipType = 0;
    _likedListId = 0;
    await _saveSession();
  }

  Future<void> _ensureDeviceRegistered() async {
    await ensureInitialized();
    if (_dfid != '-' && _dfid.isNotEmpty) return;
    try {
      const aesStr = 'lumenk';
      final aesMd5 = kgMd5Hex(aesStr);
      final keyBytes = Uint8List.fromList(utf8.encode(aesMd5.substring(0, 16)));
      final ivBytes = Uint8List.fromList(utf8.encode(aesMd5.substring(16, 32)));
      final dataMap = {
        'availableRamSize': 4983533568,
        'availableRomSize': 48114719,
        'availableSDSize': 48114717,
        'batteryLevel': 100,
        'batteryStatus': 3,
        'brand': 'Redmi',
        'buildSerial': 'unknown',
        'device': 'marble',
        'imei': _guid,
        'manufacturer': 'Xiaomi',
        'uuid': _guid,
      };
      final encryptedB64 = base64Encode(
        kgAesCbcEncrypt(
          Uint8List.fromList(utf8.encode(jsonEncode(dataMap))),
          keyBytes,
          ivBytes,
        ),
      );
      final pHex = kgRsaPkcs1Hex(
        jsonEncode({'aes': aesStr, 'uid': _userid, 'token': _token}),
      );
      final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
      final qp = <String, dynamic>{
        'dfid': '-',
        'mid': _mid,
        'uuid': '-',
        'appid': kgAppId,
        'clientver': kgClientVer,
        'clienttime': ct,
        'part': 1,
        'platid': 1,
        'p': pHex,
      };
      qp['signature'] = kgSignatureAndroid(qp, encryptedB64);

      final res = await _dio.post<List<int>>(
        'https://userservice.kugou.com/risk/v3/r_register_dev',
        queryParameters: qp,
        data: encryptedB64,
        options: Options(
          headers: {
            'User-Agent': 'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi',
            'dfid': '-',
            'mid': _mid,
            'clienttime': '$ct',
            'kg-rc': '1',
            'kg-thash': '5d816a0',
            'kg-rec': '1',
            'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
          },
          responseType: ResponseType.bytes,
        ),
      );
      if (res.data != null) {
        final raw = Uint8List.fromList(res.data!);
        final dec = utf8.decode(kgAesCbcDecrypt(raw, keyBytes, ivBytes));
        final decoded = jsonDecode(dec);
        if (decoded is Map && decoded['data']?['dfid'] != null) {
          _dfid = decoded['data']['dfid'].toString();
          await _saveSession();
        }
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String baseUrl = 'https://gateway.kugou.com',
    String method = 'GET',
    Map<String, dynamic>? params,
    dynamic data,
    String encryptType = 'android',
    Map<String, String>? extraHeaders,
    bool encryptKey = false,
    bool clearDefaultParams = false,
    bool notSign = false,
    bool needDeviceReg = false,
  }) async {
    await ensureInitialized();
    if (needDeviceReg) {
      await _ensureDeviceRegistered();
    }

    final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
    final qp = <String, dynamic>{};
    if (!clearDefaultParams) {
      qp.addAll({
        'dfid': _dfid,
        'mid': _mid,
        'uuid': '-',
        'appid': kgAppId,
        'clientver': kgClientVer,
        'clienttime': ct,
      });
      if (_token.isNotEmpty) qp['token'] = _token;
      if (_userid > 0) qp['userid'] = _userid;
    }
    if (params != null) qp.addAll(params);
    if (encryptKey) {
      qp['key'] = kgSignUrlKey(
        '${qp['hash'] ?? ''}',
        _mid,
        _userid,
        _asInt(qp['appid'], kgAppId),
      );
    }

    final dataStr = data == null ? '' : (data is String ? data : jsonEncode(data));
    if (!notSign) {
      qp['signature'] = encryptType == 'web'
          ? kgSignatureWeb(qp, dataStr)
          : kgSignatureAndroid(qp, dataStr);
    }

    final headers = <String, String>{
      'User-Agent': 'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi',
      'dfid': _dfid,
      'mid': _mid,
      'clienttime': '$ct',
      'kg-rc': '1',
      'kg-thash': '5d816a0',
      'kg-rec': '1',
      'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
      ...?extraHeaders,
    };

    final res = method.toUpperCase() == 'POST'
        ? await _dio.post(
            '$baseUrl$path',
            queryParameters: qp,
            data: data,
            options: Options(headers: headers),
          )
        : await _dio.get(
            '$baseUrl$path',
            queryParameters: qp,
            options: Options(headers: headers),
          );

    final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
    if (raw is! Map) {
      throw Exception('酷狗音乐响应格式异常');
    }
    return Map<String, dynamic>.from(raw);
  }

  // ---------------------------------------------------------------------------
  // Authentication (QR / Token+UserId Cookie)
  // ---------------------------------------------------------------------------

  Future<PlatformQrSession> createQrLogin() async {
    await ensureInitialized();
    final res = await _request(
      '/v2/qrcode',
      baseUrl: 'https://login-user.kugou.com',
      params: {
        'appid': 1001,
        'type': 1,
        'plat': 4,
        'qrcode_txt':
            'https://h5.kugou.com/apps/loginQRCode/html/index.html?appid=$kgAppId&',
        'srcappid': kgSrcAppId,
      },
      encryptType: 'web',
    );
    final key = res['data']?['qrcode']?.toString() ?? '';
    if (key.isEmpty) {
      throw Exception('生成酷狗登录二维码失败');
    }
    return PlatformQrSession(
      platform: MusicPlatform.kugou,
      key: key,
      qrUrl:
          'https://h5.kugou.com/apps/loginQRCode/html/index.html?qrcode=$key',
      modeLabel: '酷狗扫码登录',
    );
  }

  Future<QrCheckResult> pollQrLogin(String key) async {
    final res = await _request(
      '/v2/get_userinfo_qrcode',
      baseUrl: 'https://login-user.kugou.com',
      params: {
        'plat': 4,
        'appid': kgAppId,
        'srcappid': kgSrcAppId,
        'qrcode': key,
      },
      encryptType: 'web',
    );
    final data = res['data'] as Map? ?? {};
    final status = _asInt(data['status'], 1);
    if (status == 0) {
      return const QrCheckResult(
        state: QrLoginState.expired,
        message: '二维码已过期，请点击刷新',
      );
    }
    if (status == 2) {
      return const QrCheckResult(
        state: QrLoginState.waitingConfirm,
        message: '已扫码，请在酷狗音乐 App 中确认登录…',
      );
    }
    if (status == 4) {
      final token = data['token']?.toString() ?? '';
      final uid = _asInt(data['userid']);
      if (token.isNotEmpty && uid > 0) {
        _token = token;
        _userid = uid;
        await _saveSession();
        final profile = await fetchUserProfile();
        return QrCheckResult(
          state: QrLoginState.success,
          message: '酷狗音乐登录成功',
          nickname: profile?.nickname,
          avatarUrl: profile?.avatarUrl,
        );
      }
    }
    return const QrCheckResult(
      state: QrLoginState.waitingScan,
      message: '请使用手机酷狗音乐 App 扫码登录',
    );
  }

  Future<UserProfile?> loginWithCookie(String rawCookie) async {
    await ensureInitialized();
    final pairs = <String, String>{};
    for (final seg in rawCookie.split(';')) {
      final idx = seg.indexOf('=');
      if (idx <= 0) continue;
      pairs[seg.substring(0, idx).trim()] = seg.substring(idx + 1).trim();
    }
    final token = pairs['token'] ?? '';
    final uid = _asInt(pairs['userid'] ?? pairs['uid']);
    if (token.isEmpty || uid <= 0) {
      throw Exception('Cookie 中缺少酷狗 userid 或 token（格式: userid=xxx;token=yyy）');
    }
    _userid = uid;
    _token = token;
    await _saveSession();
    final profile = await fetchUserProfile();
    if (profile == null) {
      await logout();
      throw Exception('酷狗凭证无效或已过期');
    }
    return profile;
  }

  Future<UserProfile?> fetchUserProfile() async {
    await ensureInitialized();
    if (!isLoggedIn) return null;
    try {
      final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
      final pk = kgRsaPkcs1Hex(
        jsonEncode({'token': _token, 'clienttime': ct}),
      ).toUpperCase();
      final res = await _request(
        '/v3/get_my_info',
        method: 'POST',
        params: {'plat': 1},
        data: {
          'visit_time': ct,
          'usertype': 1,
          'p': pk,
          'userid': _userid,
        },
        extraHeaders: {'x-router': 'usercenter.kugou.com'},
        needDeviceReg: true,
      );
      final data = res['data'] as Map? ?? {};
      if (data.isNotEmpty) {
        _nickname =
            (data['nickname'] ?? data['username'] ?? _nickname).toString();
        _avatarUrl = _normalizeCover(
          (data['pic'] ?? data['avatar'] ?? _avatarUrl).toString(),
        );
        _vipType = _asInt(data['vip_type'], _vipType);
      }
      await _saveSession();
      return cachedProfile;
    } catch (_) {
      return cachedProfile;
    }
  }

  // ---------------------------------------------------------------------------
  // Discovery / Browse
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getRecommendPlaylists({int limit = 15}) async {
    final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
    final res = await _request(
      '/v2/special_recommend',
      method: 'POST',
      data: {
        'appid': kgAppId,
        'mid': _mid,
        'clientver': kgClientVer,
        'platform': 'android',
        'clienttime': '$ct',
        'userid': _userid,
        'module_id': 1,
        'page': 1,
        'pagesize': limit,
        'key': kgSignParamsKey('$ct'),
        'special_recommend': {
          'withtag': 1,
          'withsong': 1,
          'sort': 1,
          'ugc': 1,
          'is_selected': 0,
          'withrecommend': 1,
          'area_code': 1,
          'categoryid': 0,
        },
        'req_multi': 1,
        'retrun_min': 5,
        'return_special_falg': 1,
      },
      extraHeaders: {'x-router': 'specialrec.service.kugou.com'},
    );
    final raw = res['data']?['special_list'] as List<dynamic>? ?? const [];
    final out = <PlaylistItem>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final gcid = item['global_collection_id']?.toString() ?? '';
      final sid = _asInt(item['specialid']);
      if (gcid.isEmpty && sid <= 0) continue;
      out.add(
        PlaylistItem(
          id: sid > 0 ? sid : gcid.hashCode.abs(),
          sourceId: gcid.isNotEmpty ? gcid : '$sid',
          name: (item['specialname'] ?? '酷狗推荐歌单').toString(),
          coverImgUrl: _normalizeCover(item['imgurl']?.toString()),
          description: (item['intro'] ?? '').toString(),
          trackCount: _asInt(item['songcount']),
          playCount: _asInt(item['playcount']),
          creatorName: (item['nickname'] ?? '').toString(),
          platform: MusicPlatform.kugou,
        ),
      );
    }
    return out;
  }

  Future<List<SongItem>> getDailyRecommendSongs() async {
    if (isLoggedIn) {
      try {
        final res = await _request(
          '/everyday_song_recommend',
          method: 'POST',
          params: {'platform': 'ios'},
          extraHeaders: {'x-router': 'everydayrec.service.kugou.com'},
        );
        final list = (res['data']?['song_list'] ??
                res['data']?['lists'] ??
                res['data']?['songs']) as List<dynamic>? ??
            const [];
        final tracks = list
            .whereType<Map<String, dynamic>>()
            .map(_parseSong)
            .where((s) => s.hasIdentity)
            .toList();
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {}
    }

    final ranks = await getTopLists();
    if (ranks.isNotEmpty) {
      final first = ranks.first;
      final detail = await getPlaylistDetail(first.toTarget());
      return detail.tracks.take(20).toList();
    }
    return [];
  }

  Future<List<PlaylistItem>> getTopLists() async {
    final res = await _request('/mobileservice/api/v5/rank/rec_rank_list');
    final list = res['data']?['list'] as List<dynamic>? ?? const [];
    final out = <PlaylistItem>[];
    for (final item in list) {
      if (item is! Map) continue;
      final rankId = _asInt(item['rankid'] ?? item['rank_id']);
      if (rankId <= 0) continue;
      final cover = _normalizeCover(
        (item['imgurl'] ?? item['banner7url'] ?? item['bannerurl'] ?? '')
            .toString(),
      );
      out.add(
        PlaylistItem(
          id: rankId,
          sourceId: '$rankId',
          name: (item['rankname'] ?? '酷狗榜单').toString(),
          coverImgUrl: cover,
          description: (item['intro'] ?? '').toString(),
          playCount: _asInt(item['play_times']),
          platform: MusicPlatform.kugou,
          isChart: true,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Library & Mutations
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getUserPlaylists() async {
    await ensureInitialized();
    if (!isLoggedIn) return [];
    final res = await _request(
      '/v7/get_all_list',
      method: 'POST',
      params: {'plat': 1, 'userid': _userid, 'token': _token},
      data: {
        'userid': _userid,
        'token': _token,
        'total_ver': 979,
        'type': 2,
        'page': 1,
        'pagesize': 100,
      },
      extraHeaders: {'x-router': 'cloudlist.service.kugou.com'},
    );
    final info = res['data']?['info'] as List<dynamic>? ?? const [];
    final out = <PlaylistItem>[];
    for (final entry in info) {
      if (entry is! Map) continue;
      final lid = _asInt(entry['listid']);
      final gcid = entry['global_collection_id']?.toString() ?? '';
      final name = (entry['name'] ?? '未命名歌单').toString();
      final isLiked = name == '我喜欢' || lid == 2;
      if (isLiked && lid > 0) {
        _likedListId = lid;
      }
      final createUid = _asInt(entry['list_create_userid']);
      final isSubscribed = !isLiked && createUid > 0 && createUid != _userid;
      out.add(
        PlaylistItem(
          id: lid > 0 ? lid : gcid.hashCode.abs(),
          sourceId: gcid.isNotEmpty ? gcid : '$lid',
          listId: lid,
          name: isLiked ? '我喜欢的音乐' : name,
          coverImgUrl: _normalizeCover(entry['pic']?.toString()),
          description: (entry['intro'] ?? '').toString(),
          trackCount: _asInt(entry['count']),
          creatorName:
              (entry['list_create_username'] ?? _nickname).toString(),
          creatorUserId: createUid > 0 ? createUid : _userid,
          platform: MusicPlatform.kugou,
          isLikedPlaylist: isLiked,
          isSubscribed: isSubscribed,
        ),
      );
    }
    await _saveSession();
    return out;
  }

  Future<Set<String>> getLikedSongKeys() async {
    await ensureInitialized();
    if (!isLoggedIn) return {};
    if (_likedListId <= 0) {
      await getUserPlaylists();
    }
    if (_likedListId <= 0) return {};
    try {
      final det = await getPlaylistDetail(
        MediaTarget(
          platform: MusicPlatform.kugou,
          id: _likedListId,
          listId: _likedListId,
          title: '我喜欢的音乐',
          isLikedPlaylist: true,
        ),
      );
      return det.tracks.map((s) => s.uniqueKey).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<PlaylistDetailResult> getPlaylistDetail(MediaTarget target) async {
    if (target.isChart) {
      final res = await _request(
        '/openapi/kmr/v2/rank/audio',
        method: 'POST',
        data: {
          'show_portrait_mv': 1,
          'show_type_total': 1,
          'filter_original_remarks': 1,
          'area_code': 1,
          'pagesize': 100,
          'rank_cid': 0,
          'type': 1,
          'page': 1,
          'rank_id': target.id,
        },
        extraHeaders: {'kg-tid': '369'},
      );
      final songList = res['data']?['songlist'] as List<dynamic>? ?? const [];
      final tracks = songList
          .whereType<Map<String, dynamic>>()
          .map(_parseSong)
          .where((s) => s.hasIdentity)
          .toList();
      final cover = (target.coverUrl?.isNotEmpty ?? false)
          ? target.coverUrl!
          : (tracks.isNotEmpty ? tracks.first.coverUrl : '');
      return PlaylistDetailResult(
        playlist: PlaylistItem(
          id: target.id,
          sourceId: '${target.id}',
          name: target.title ?? '酷狗榜单',
          coverImgUrl: cover,
          trackCount: tracks.length,
          platform: MusicPlatform.kugou,
          isChart: true,
        ),
        tracks: tracks,
      );
    }

    if (target.listId > 0 && isLoggedIn) {
      final res = await _request(
        '/v4/get_list_all_file_v3',
        method: 'POST',
        data: {
          'listid': target.listId,
          'userid': _userid,
          'type': 0,
          'page': 1,
          'pagesize': 300,
          'area_code': 1,
          'allplatform': 1,
          'show_cover': 1,
          'token': _token,
        },
        extraHeaders: {'x-router': 'cloudlist.service.kugou.com'},
      );
      final list =
          (res['data']?['info'] ?? res['data']?['songs']) as List<dynamic>? ??
              const [];
      final tracks = list
          .whereType<Map<String, dynamic>>()
          .map(_parseSong)
          .where((s) => s.hasIdentity)
          .toList();
      final cover = (target.coverUrl?.isNotEmpty ?? false)
          ? target.coverUrl!
          : (tracks.isNotEmpty ? tracks.first.coverUrl : '');
      return PlaylistDetailResult(
        playlist: PlaylistItem(
          id: target.id > 0 ? target.id : target.listId,
          sourceId: target.sourceId,
          listId: target.listId,
          name: target.isLikedPlaylist
              ? '我喜欢的音乐'
              : (target.title ?? '酷狗歌单'),
          coverImgUrl: cover,
          trackCount: tracks.length,
          creatorName: _nickname,
          creatorUserId: _userid,
          platform: MusicPlatform.kugou,
          isLikedPlaylist: target.isLikedPlaylist,
        ),
        tracks: tracks,
      );
    }

    final gcid = target.sourceId ?? '';
    if (gcid.isEmpty) {
      return PlaylistDetailResult(
        playlist: PlaylistItem(
          id: target.id,
          name: target.title ?? '酷狗歌单',
          coverImgUrl: target.coverUrl ?? '',
          platform: MusicPlatform.kugou,
        ),
        tracks: const [],
      );
    }

    final tracksRes = await _request(
      '/pubsongs/v2/get_other_list_file_nofilt',
      params: {
        'area_code': 1,
        'begin_idx': 0,
        'plat': 1,
        'type': 1,
        'mode': 1,
        'personal_switch': 1,
        'extend_fields': 'abtags,hot_cmt,popularization',
        'pagesize': 100,
        'global_collection_id': gcid,
      },
    );
    final data = tracksRes['data'] as Map? ?? {};
    final listInfo = data['list_info'] as Map? ?? {};
    final rawSongs =
        (data['songs'] ?? data['info']) as List<dynamic>? ?? const [];
    final tracks = rawSongs
        .whereType<Map<String, dynamic>>()
        .map(_parseSong)
        .where((s) => s.hasIdentity)
        .toList();
    final cover = _normalizeCover(
      (listInfo['pic'] ??
              target.coverUrl ??
              (tracks.isNotEmpty ? tracks.first.coverUrl : ''))
          .toString(),
    );
    return PlaylistDetailResult(
      playlist: PlaylistItem(
        id: _asInt(listInfo['specialid'], target.id),
        sourceId: gcid,
        name: (listInfo['name'] ?? target.title ?? '酷狗歌单').toString(),
        coverImgUrl: cover,
        description: (listInfo['intro'] ?? '').toString(),
        trackCount: _asInt(data['count'], tracks.length),
        creatorName: (listInfo['list_create_username'] ?? '').toString(),
        platform: MusicPlatform.kugou,
      ),
      tracks: tracks,
    );
  }

  Future<({bool ok, String? error})> likeSong(
    SongItem song, {
    required bool like,
  }) async {
    if (!isLoggedIn) {
      return (ok: false, error: '请先登录酷狗音乐账号');
    }
    if (_likedListId <= 0) {
      await getUserPlaylists();
    }
    if (_likedListId <= 0) {
      return (ok: false, error: '未找到酷狗“我喜欢”歌单 ID');
    }
    return manipulatePlaylistTracks(
      playlist: PlaylistItem(
        id: _likedListId,
        listId: _likedListId,
        name: '我喜欢的音乐',
        coverImgUrl: '',
        platform: MusicPlatform.kugou,
        isLikedPlaylist: true,
      ),
      song: song,
      add: like,
    );
  }

  Future<({bool ok, String? error})> manipulatePlaylistTracks({
    required PlaylistItem playlist,
    required SongItem song,
    required bool add,
  }) async {
    if (!isLoggedIn) {
      return (ok: false, error: '请先登录酷狗音乐账号');
    }
    final listId = playlist.listId > 0 ? playlist.listId : playlist.id;
    if (listId <= 0) {
      return (ok: false, error: '酷狗歌单缺少 listId');
    }
    try {
      if (add) {
        final hash = song.hash ?? song.sourceId ?? '';
        if (hash.isEmpty) {
          return (ok: false, error: '酷狗歌曲缺少 hash 标识');
        }
        final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();
        final res = await _request(
          '/cloudlist.service/v6/add_song',
          method: 'POST',
          params: {
            'last_time': ct,
            'last_area': 'gztx',
            'userid': _userid,
            'token': _token,
          },
          data: {
            'userid': _userid,
            'token': _token,
            'listid': listId,
            'list_ver': 0,
            'type': 0,
            'slow_upload': 1,
            'scene': 'false;null',
            'data': [
              {
                'number': 1,
                'name': '${song.artistNames} - ${song.name}',
                'hash': hash,
                'size': 0,
                'sort': 0,
                'timelen': song.duration.inMilliseconds,
                'bitrate': 0,
                'album_id': song.album.id,
                'mixsongid': song.mixSongId,
              },
            ],
          },
        );
        if (_asInt(res['status']) == 1) {
          return (ok: true, error: null);
        }
        return (
          ok: false,
          error: res['error']?.toString() ?? '添加到酷狗歌单失败 (${res['error_code']})',
        );
      } else {
        if (song.fileId <= 0) {
          return (ok: false, error: '移除酷狗歌单歌曲需要 fileid');
        }
        final res = await _request(
          '/v4/delete_songs',
          method: 'POST',
          data: {
            'listid': listId,
            'userid': _userid,
            'data': [
              {'fileid': song.fileId},
            ],
            'type': 0,
            'token': _token,
            'list_ver': 0,
          },
          extraHeaders: {'x-router': 'cloudlist.service.kugou.com'},
        );
        if (_asInt(res['status']) == 1) {
          return (ok: true, error: null);
        }
        return (ok: false, error: '从酷狗歌单移除失败 (${res['error_code']})');
      }
    } catch (e) {
      return (ok: false, error: '酷狗歌单操作失败: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Album & Artist Detail
  // ---------------------------------------------------------------------------

  Future<AlbumDetailResult> getAlbumDetail(MediaTarget target) async {
    final albumId = (target.sourceId?.isNotEmpty ?? false)
        ? target.sourceId!
        : '${target.id}';
    final results = await Future.wait([
      _request(
        '/kmr/v2/albums',
        method: 'POST',
        data: {
          'data': [
            {'album_id': albumId},
          ],
          'is_buy': 0,
          'fields':
              'album_id,album_name,publish_date,sizable_cover,intro,language,is_publish,heat,type,quality,authors,exclusive,author_name,trans_param',
        },
        extraHeaders: {'x-router': 'openapi.kugou.com', 'kg-tid': '255'},
      ).catchError((_) => <String, dynamic>{}),
      _request(
        '/v1/album_audio/lite',
        method: 'POST',
        data: {
          'album_id': albumId,
          'is_buy': '',
          'page': 1,
          'pagesize': 50,
        },
        extraHeaders: {'x-router': 'openapi.kugou.com', 'kg-tid': '255'},
      ),
    ]);

    final detList = results[0]['data'] as List<dynamic>? ?? const [];
    final detMap = detList.isNotEmpty && detList.first is Map
        ? detList.first as Map
        : const <String, dynamic>{};

    final rawSongs = results[1]['data']?['songs'] as List<dynamic>? ?? const [];
    final tracks = rawSongs
        .whereType<Map<String, dynamic>>()
        .map(_parseSong)
        .where((s) => s.hasIdentity)
        .toList();

    final rawAuthors = detMap['authors'] as List<dynamic>? ?? const [];
    final artists = rawAuthors
        .whereType<Map<String, dynamic>>()
        .map(
          (a) => ArtistItem(
            id: _asInt(a['author_id']),
            sourceId: '${_asInt(a['author_id'])}',
            name: (a['author_name'] ?? '').toString(),
            platform: MusicPlatform.kugou,
          ),
        )
        .where((a) => a.name.isNotEmpty)
        .toList();

    final pic = _normalizeCover(
      (detMap['sizable_cover'] ??
              target.coverUrl ??
              (tracks.isNotEmpty ? tracks.first.coverUrl : ''))
          .toString(),
    );

    return AlbumDetailResult(
      album: AlbumItem(
        id: _asInt(detMap['album_id'], target.id),
        sourceId: albumId,
        name: (detMap['album_name'] ?? target.title ?? '酷狗专辑').toString(),
        picUrl: pic,
        artistName: (detMap['author_name'] ??
                (artists.isNotEmpty ? artists.map((a) => a.name).join(' / ') : ''))
            .toString(),
        artists: artists,
        trackCount: _asInt(results[1]['data']?['total'], tracks.length),
        publishTimeText: detMap['publish_date']?.toString(),
        description: (detMap['intro'] ?? '').toString().trim(),
        platform: MusicPlatform.kugou,
      ),
      tracks: tracks,
    );
  }

  Future<ArtistDetailResult> getArtistDetail(MediaTarget target) async {
    final authorId = (target.sourceId?.isNotEmpty ?? false)
        ? target.sourceId!
        : '${target.id}';
    final ct = (DateTime.now().millisecondsSinceEpoch / 1000).floor();

    final results = await Future.wait([
      _request(
        '/kmr/v3/author',
        method: 'POST',
        data: {'author_id': authorId},
        extraHeaders: {'x-router': 'openapi.kugou.com', 'kg-tid': '36'},
      ).catchError((_) => <String, dynamic>{}),
      _request(
        '/kmr/v1/audio_group/author',
        baseUrl: 'https://openapi.kugou.com',
        method: 'POST',
        data: {
          'appid': kgAppId,
          'clientver': kgClientVer,
          'mid': _mid,
          'clienttime': ct,
          'key': kgSignParamsKey('$ct'),
          'author_id': authorId,
          'pagesize': 30,
          'page': 1,
          'sort': 1,
          'area_code': 'all',
        },
        extraHeaders: {'x-router': 'openapi.kugou.com', 'kg-tid': '220'},
      ).catchError((_) => <String, dynamic>{}),
      _request(
        '/kmr/v1/author/albums',
        method: 'POST',
        data: {
          'author_id': authorId,
          'pagesize': 30,
          'page': 1,
          'sort': 3,
          'category': 1,
          'area_code': 'all',
        },
        extraHeaders: {'x-router': 'openapi.kugou.com', 'kg-tid': '36'},
      ).catchError((_) => <String, dynamic>{}),
    ]);

    final detData = results[0]['data'] as Map? ?? {};
    final songData = results[1]['data'] as List<dynamic>? ?? const [];
    final albumData = results[2]['data'] as List<dynamic>? ?? const [];

    final hotSongs = songData
        .whereType<Map<String, dynamic>>()
        .map(_parseSong)
        .where((s) => s.hasIdentity)
        .toList();

    final albums = <AlbumItem>[];
    for (final raw in albumData) {
      if (raw is! Map) continue;
      final aid = _asInt(raw['album_id'] ?? raw['albumid']);
      if (aid <= 0) continue;
      albums.add(
        AlbumItem(
          id: aid,
          sourceId: '$aid',
          name: (raw['album_name'] ?? raw['albumname'] ?? '未知专辑').toString(),
          picUrl: _normalizeCover(raw['sizable_cover']?.toString()),
          artistName: (raw['author_name'] ?? detData['author_name'] ?? '').toString(),
          publishTimeText: raw['publish_date']?.toString(),
          company: (raw['publish_company'] ?? '').toString(),
          platform: MusicPlatform.kugou,
        ),
      );
    }

    final introSections = <ArtistIntroSection>[];
    final longIntro = detData['long_intro'] as List<dynamic>? ?? const [];
    final introBuf = StringBuffer();
    for (final sec in longIntro) {
      if (sec is! Map) continue;
      final text = (sec['content'] ?? '').toString().trim();
      final title = (sec['title'] ?? '').toString().trim();
      if (text.isNotEmpty) {
        if (title.isNotEmpty) {
          introSections.add(ArtistIntroSection(title: title, text: text));
        } else {
          introBuf.writeln(text);
        }
      }
    }
    final briefDesc = (detData['intro'] ?? introBuf.toString()).toString().trim();

    return ArtistDetailResult(
      artist: ArtistItem(
        id: _asInt(detData['author_id'], target.id),
        sourceId: authorId,
        name: (detData['author_name'] ?? target.title ?? '酷狗艺人').toString(),
        picUrl: _normalizeCover(
          (detData['sizable_avatar'] ?? target.coverUrl ?? '').toString(),
        ),
        briefDesc: briefDesc,
        musicSize: hotSongs.length,
        albumSize: _asInt(detData['album_count'], albums.length),
        platform: MusicPlatform.kugou,
      ),
      hotSongs: hotSongs,
      albums: albums,
      introductions: introSections,
    );
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<List<SongItem>> searchSongs(String keywords, {int limit = 30}) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final res = await _request(
      '/v2/search/song',
      params: {
        'keyword': trimmed,
        'page': 1,
        'pagesize': limit,
        'platform': 'AndroidFilter',
        'iscorrection': 1,
        'privilegefilter': 0,
        'area_code': 1,
        'dopicfull': 1,
      },
      extraHeaders: {'x-router': 'complexsearch.kugou.com'},
    );
    final raw = res['data']?['lists'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(_parseSong)
        .where((s) => s.hasIdentity)
        .toList();
  }

  Future<List<PlaylistItem>> searchPlaylists(
    String keywords, {
    int limit = 16,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final res = await _request(
      '/v1/search/special',
      params: {
        'albumhide': 0,
        'iscorrection': 1,
        'keyword': trimmed,
        'nocollect': 0,
        'page': 1,
        'pagesize': limit,
        'platform': 'AndroidFilter',
      },
      extraHeaders: {'x-router': 'complexsearch.kugou.com'},
    );
    final raw = res['data']?['lists'] as List<dynamic>? ?? const [];
    final out = <PlaylistItem>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final sid = _asInt(item['specialid']);
      final gid = item['gid']?.toString() ?? '';
      if (sid <= 0 && gid.isEmpty) continue;
      out.add(
        PlaylistItem(
          id: sid > 0 ? sid : gid.hashCode.abs(),
          sourceId: gid.isNotEmpty ? gid : '$sid',
          name: _cleanHtml((item['specialname'] ?? '酷狗歌单').toString()),
          coverImgUrl: _normalizeCover(item['img']?.toString()),
          description: _cleanHtml((item['intro'] ?? '').toString()),
          trackCount: _asInt(item['song_count']),
          playCount: _asInt(item['play_count']),
          creatorName: (item['nickname'] ?? '').toString(),
          platform: MusicPlatform.kugou,
        ),
      );
    }
    return out;
  }

  Future<List<ArtistItem>> searchArtists(
    String keywords, {
    int limit = 15,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final res = await _request(
      '/v1/search/author',
      params: {
        'albumhide': 0,
        'iscorrection': 1,
        'keyword': trimmed,
        'nocollect': 0,
        'page': 1,
        'pagesize': limit,
        'platform': 'AndroidFilter',
      },
      extraHeaders: {'x-router': 'complexsearch.kugou.com'},
    );
    final raw = res['data']?['lists'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(
          (item) {
            final aid = _asInt(item['AuthorId']);
            return ArtistItem(
              id: aid,
              sourceId: '$aid',
              name: _cleanHtml((item['AuthorName'] ?? '未知艺人').toString()),
              picUrl: _normalizeCover(item['Avatar']?.toString()),
              musicSize: _asInt(item['AudioCount']),
              albumSize: _asInt(item['AlbumCount']),
              platform: MusicPlatform.kugou,
            );
          },
        )
        .where((a) => a.hasIdentity)
        .toList();
  }

  Future<List<AlbumItem>> searchAlbums(
    String keywords, {
    int limit = 16,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final res = await _request(
      '/v1/search/album',
      params: {
        'keyword': trimmed,
        'page': 1,
        'pagesize': limit,
        'platform': 'AndroidFilter',
        'iscorrection': 1,
        'category': '1',
        'sorttype': 0,
        'searchsong': 0,
      },
      extraHeaders: {'x-router': 'complexsearch.kugou.com'},
    );
    final raw = res['data']?['lists'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(
          (item) {
            final aid = _asInt(item['albumid']);
            final singersRaw = item['singers'] as List<dynamic>? ?? const [];
            final artists = singersRaw
                .whereType<Map>()
                .map(
                  (s) => ArtistItem(
                    id: _asInt(s['id']),
                    sourceId: '${_asInt(s['id'])}',
                    name: _cleanHtml((s['name'] ?? '').toString()),
                    platform: MusicPlatform.kugou,
                  ),
                )
                .where((a) => a.name.isNotEmpty)
                .toList();
            return AlbumItem(
              id: aid,
              sourceId: '$aid',
              name: _cleanHtml((item['albumname'] ?? '未知专辑').toString()),
              picUrl: _normalizeCover(item['img']?.toString()),
              artistName: _cleanHtml(
                (item['singer'] ??
                        artists.map((a) => a.name).join(' / '))
                    .toString(),
              ),
              artists: artists,
              trackCount: _asInt(item['songcount']),
              publishTimeText: item['publish_time']?.toString(),
              description: _cleanHtml((item['intro'] ?? '').toString()),
              company: (item['company'] ?? '').toString(),
              platform: MusicPlatform.kugou,
            );
          },
        )
        .where((a) => a.hasIdentity)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Playback URL & Lyrics
  // ---------------------------------------------------------------------------

  Future<SongUrlInfo?> getSongUrlInfo(
    SongItem song, {
    AudioQuality quality = AudioQuality.lossless,
  }) async {
    final hash = (song.hash ?? song.sourceId ?? '').trim();
    if (hash.isEmpty) return null;

    final qualityCode = switch (quality) {
      AudioQuality.hires => 'high',
      AudioQuality.lossless => 'flac',
      AudioQuality.exhigh => '320',
      AudioQuality.standard => '128',
    };

    for (final tryFreePart in [0, 1]) {
      for (final q in {qualityCode, '320', '128'}) {
        try {
          final res = await _request(
            '/v5/url',
            params: {
              'album_id': song.album.id,
              'area_code': 1,
              'hash': hash.toLowerCase(),
              'ssa_flag': 'is_fromtrack',
              'version': 11430,
              'page_id': 151369488,
              'quality': q,
              'album_audio_id': song.mixSongId,
              'behavior': 'play',
              'pid': 2,
              'cmd': 26,
              'pidversion': 3001,
              'IsFreePart': tryFreePart,
              'ppage_id': '463467626,350369493,788954147',
              'cdnBackup': 1,
              'module': '',
              'clientver': 11430,
            },
            extraHeaders: {'x-router': 'trackercdn.kugou.com'},
            encryptKey: true,
          );
          final urls = (res['url'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .where((u) => u.isNotEmpty)
              .toList();
          if (urls.isNotEmpty && _asInt(res['status']) == 1) {
            final ext = (res['extName'] ?? 'mp3').toString().toLowerCase();
            final br = _asInt(res['bitRate'], 128) * 1000;
            final level = (ext == 'flac' || br >= 700000)
                ? 'lossless'
                : (br >= 300000 ? 'exhigh' : 'standard');
            return SongUrlInfo(
              url: urls.first,
              type: ext,
              bitrate: br,
              sampleRate: 44100,
              level: level,
              isTrial: tryFreePart == 1,
            );
          }
        } catch (_) {}
      }
    }
    return null;
  }

  Future<LyricResult> getLyric(SongItem song) async {
    final hash = (song.hash ?? song.sourceId ?? '').trim();
    try {
      final res = await _dio.get(
        'https://lyrics.kugou.com/search',
        queryParameters: {
          'ver': 1,
          'man': 'yes',
          'client': 'pc',
          'keyword': '${song.artistNames} - ${song.name}',
          'duration': song.duration.inMilliseconds > 0
              ? song.duration.inMilliseconds
              : 200000,
          if (hash.isNotEmpty) 'hash': hash,
        },
      );
      final map = res.data is String ? jsonDecode(res.data as String) : res.data;
      if (map is! Map) return const LyricResult(lines: []);
      final cands = map['candidates'] as List<dynamic>? ?? const [];
      if (cands.isEmpty) return const LyricResult(lines: []);
      final first = cands.first as Map;
      final id = first['id'];
      final accessKey = first['accesskey']?.toString() ?? '';
      if (id == null || accessKey.isEmpty) return const LyricResult(lines: []);

      final dl = await _request(
        '/download',
        baseUrl: 'https://lyrics.kugou.com',
        params: {
          'ver': 1,
          'client': 'android',
          'id': id,
          'accesskey': accessKey,
          'fmt': 'krc',
          'charset': 'utf8',
        },
      );
      final b64 = dl['content']?.toString() ?? '';
      if (b64.isEmpty) return const LyricResult(lines: []);
      final krc = kgDecodeKrc(b64);
      final lrcText = kgConvertKrcToLrc(krc);
      if (lrcText.isNotEmpty) {
        return LyricResult(lines: LyricLine.parseLrc(lrcText));
      }
      final plainText = utf8.decode(base64Decode(b64.trim()), allowMalformed: true);
      return LyricResult(lines: LyricLine.parseLrc(plainText));
    } catch (_) {
      return const LyricResult(lines: []);
    }
  }

  // ---------------------------------------------------------------------------
  // Parsing Helpers
  // ---------------------------------------------------------------------------

  SongItem _parseSong(Map<String, dynamic> raw) {
    final base = raw['base'] is Map ? raw['base'] as Map : const {};
    final audioInfo =
        raw['audio_info'] is Map ? raw['audio_info'] as Map : const {};
    final albumInfo =
        raw['album_info'] is Map ? raw['album_info'] as Map : const {};
    final albumInfoAlt =
        raw['albuminfo'] is Map ? raw['albuminfo'] as Map : const {};

    final hash = (raw['FileHash'] ??
            raw['hash'] ??
            audioInfo['hash'] ??
            raw['SQFileHash'] ??
            raw['HQFileHash'] ??
            '')
        .toString()
        .trim();

    final songName = _cleanHtml(
      (raw['SongName'] ??
              raw['songname'] ??
              base['audio_name'] ??
              raw['name'] ??
              '未知歌曲')
          .toString(),
    );
    final rawSingerText = _cleanHtml(
      (raw['SingerName'] ?? raw['author_name'] ?? '').toString(),
    );

    final authorsRaw =
        (raw['Singers'] ?? raw['authors'] ?? raw['singerinfo']) as List<dynamic>? ??
            const [];
    final artists = <ArtistItem>[];
    for (final entry in authorsRaw) {
      if (entry is! Map) continue;
      final aid = _asInt(entry['id'] ?? entry['author_id']);
      final name = _cleanHtml(
        (entry['name'] ?? entry['author_name'] ?? '').toString(),
      );
      if (name.isEmpty) continue;
      artists.add(
        ArtistItem(
          id: aid,
          sourceId: aid > 0 ? '$aid' : null,
          name: name,
          picUrl: _normalizeCover(
            (entry['sizable_avatar'] ?? entry['avatar'] ?? '').toString(),
          ),
          platform: MusicPlatform.kugou,
        ),
      );
    }
    if (artists.isEmpty && rawSingerText.isNotEmpty) {
      for (final seg in rawSingerText.split(RegExp(r'[/、,]'))) {
        final name = seg.trim();
        if (name.isNotEmpty) {
          artists.add(
            ArtistItem(id: 0, name: name, platform: MusicPlatform.kugou),
          );
        }
      }
    }

    final albumId = _asInt(
      raw['AlbumID'] ??
          raw['album_id'] ??
          albumInfo['album_id'] ??
          albumInfoAlt['id'],
    );
    final albumName = _cleanHtml(
      (raw['AlbumName'] ??
              albumInfo['album_name'] ??
              albumInfoAlt['name'] ??
              raw['album_name'] ??
              '')
          .toString(),
    );
    final cover = _normalizeCover(
      (raw['Image'] ??
              raw['cover'] ??
              albumInfo['sizable_cover'] ??
              raw['AlbumImage'] ??
              '')
          .toString(),
    );

    final durationMs = raw['timelen'] != null
        ? _asInt(raw['timelen'])
        : (audioInfo['timelength'] != null
            ? _asInt(audioInfo['timelength'])
            : (audioInfo['duration'] != null
                ? _asInt(audioInfo['duration']) * 1000
                : _asInt(raw['Duration']) * 1000));

    final mixSongId = _asInt(raw['MixSongID'] ?? raw['mixsongid'] ?? raw['album_audio_id']);
    final audioId = _asInt(raw['Audioid'] ?? raw['audio_id'] ?? base['audio_id']);
    final numericId = audioId > 0
        ? audioId
        : (mixSongId > 0 ? mixSongId : (hash.isNotEmpty ? hash.hashCode.abs() : 0));

    final privilege = _asInt(raw['Privilege'] ?? raw['privilege']);
    final payType = _asInt(raw['PayType'] ?? raw['pay_type']);

    return SongItem(
      id: numericId,
      name: songName.contains(' - ') && rawSingerText.isNotEmpty && songName.startsWith(rawSingerText)
          ? songName.substring(rawSingerText.length).replaceFirst(RegExp(r'^\s*-\s*'), '')
          : songName,
      artists: artists,
      album: AlbumItem(
        id: albumId,
        sourceId: albumId > 0 ? '$albumId' : null,
        name: albumName.isNotEmpty ? albumName : '未知专辑',
        picUrl: cover,
        artistName: artists.map((a) => a.name).join(' / '),
        artists: artists,
        platform: MusicPlatform.kugou,
      ),
      duration: Duration(milliseconds: durationMs),
      fee: (privilege == 10 || payType == 3) ? 1 : 0,
      platform: MusicPlatform.kugou,
      sourceId: hash,
      hash: hash,
      mixSongId: mixSongId,
      fileId: _asInt(raw['fileid']),
    );
  }

  static String _normalizeCover(String? raw, {int size = 400}) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return '';
    return s.replaceAll('{size}', '$size');
  }

  static String _cleanHtml(String s) =>
      s.replaceAll(RegExp(r'<[^>]*>'), '').trim();

  static int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }
}
