import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/music_models.dart';
import '../crypto/qq_sign.dart';
import '../system/app_paths.dart';
import 'netease_client.dart';

enum QrCheckEventPlatform {
  waiting,
  scanned,
  confirmed,
  expired,
  refused,
}

class PlatformQrSession {
  final MusicPlatform platform;
  final String key;
  final String? qrUrl;
  final List<int>? imageBytes;
  final String? modeLabel;

  const PlatformQrSession({
    required this.platform,
    required this.key,
    this.qrUrl,
    this.imageBytes,
    this.modeLabel,
  });
}

class QQMusicClient {
  QQMusicClient._internal() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        validateStatus: (_) => true,
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Referer': 'https://y.qq.com/',
          'Origin': 'https://y.qq.com',
        },
      ),
    );
    _authDio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        validateStatus: (_) => true,
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      ),
    );
    _authDio.interceptors.add(CookieManager(_authCookieJar));
  }

  static final QQMusicClient instance = QQMusicClient._internal();

  late final Dio _dio;
  late final Dio _authDio;
  final CookieJar _authCookieJar = CookieJar();
  bool _initialized = false;

  int _musicId = 0;
  String _strMusicId = '';
  String _musicKey = '';
  String _encryptUin = '';
  int _loginType = 2;
  String _nickname = '';
  String _avatarUrl = '';
  int _vipType = 0;
  final String _guid = _generateGuid();

  static String _generateGuid() {
    final rng = Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(16).toRadixString(16),
    ).join();
  }

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    await _loadSession();
  }

  bool get isLoggedIn => _musicId > 0 && _musicKey.isNotEmpty;
  int get musicId => _musicId;
  String get encryptUin => _encryptUin;

  UserProfile? get cachedProfile => isLoggedIn
      ? UserProfile(
          userId: _musicId,
          nickname: _nickname.isNotEmpty ? _nickname : 'QQ音乐用户',
          avatarUrl: _avatarUrl,
          vipType: _vipType,
          platform: MusicPlatform.qq,
          secondaryId: _encryptUin,
        )
      : null;

  Future<File?> _getSessionFile() async {
    if (!(Platform.isWindows || Platform.isAndroid || Platform.isIOS)) {
      return null;
    }
    final dir = await AppPaths.getDataDir();
    if (dir == null) return null;
    return File(AppPaths.join(dir.path, 'qq_session.json'));
  }

  Future<void> _loadSession() async {
    try {
      String? raw;
      final file = await _getSessionFile();
      if (file != null && await file.exists()) {
        raw = await file.readAsString();
      } else {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString('qq_session_v1');
      }
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return;
      _musicId = (map['musicid'] as num?)?.toInt() ?? 0;
      _strMusicId = map['strMusicId']?.toString() ?? (_musicId > 0 ? '$_musicId' : '');
      _musicKey = map['musickey']?.toString() ?? '';
      _encryptUin = map['encryptUin']?.toString() ?? '';
      _loginType = (map['loginType'] as num?)?.toInt() ?? 2;
      _nickname = map['nickname']?.toString() ?? '';
      _avatarUrl = map['avatarUrl']?.toString() ?? '';
      _vipType = (map['vipType'] as num?)?.toInt() ?? 0;
    } catch (_) {}
  }

  Future<void> _saveSession() async {
    final payload = jsonEncode({
      'musicid': _musicId,
      'strMusicId': _strMusicId,
      'musickey': _musicKey,
      'encryptUin': _encryptUin,
      'loginType': _loginType,
      'nickname': _nickname,
      'avatarUrl': _avatarUrl,
      'vipType': _vipType,
    });
    try {
      final file = await _getSessionFile();
      if (file != null) {
        await file.writeAsString(payload);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('qq_session_v1', payload);
    } catch (_) {}
  }

  Future<void> logout() async {
    await ensureInitialized();
    _musicId = 0;
    _strMusicId = '';
    _musicKey = '';
    _encryptUin = '';
    _nickname = '';
    _avatarUrl = '';
    _vipType = 0;
    try {
      final file = await _getSessionFile();
      if (file != null && await file.exists()) {
        await file.delete();
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('qq_session_v1');
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // CGI Core
  // ---------------------------------------------------------------------------

  Map<String, String> _webComm() {
    final gtk = _musicKey.isNotEmpty ? qqHash33(_musicKey, 5381) : 5381;
    return {
      'ct': '24',
      'cv': '4747474',
      'platform': 'yqq.json',
      'chid': '0',
      'uin': _musicId > 0 ? '$_musicId' : '0',
      'g_tk': '$gtk',
      'g_tk_new_20200303': '$gtk',
      'format': 'json',
      'inCharset': 'utf-8',
      'outCharset': 'utf-8',
      'notice': '0',
      'need_new_code': '1',
    };
  }

  Map<String, String> _desktopComm() {
    final gtk = _musicKey.isNotEmpty ? qqHash33(_musicKey, 5381) : 5381;
    return {
      'ct': '19',
      'cv': '2201',
      'chid': '0',
      'uin': _musicId > 0 ? '$_musicId' : '0',
      'g_tk': '$gtk',
      'guid': _guid.toUpperCase(),
    };
  }

  Map<String, String> _androidComm() {
    return {
      'ct': '11',
      'cv': '20090008',
      'v': '20090008',
      'chid': '10003505',
      'tmeAppID': 'qqmusic',
      if (_musicId > 0) 'qq': '$_musicId',
      if (_musicKey.isNotEmpty) 'authst': _musicKey,
      if (_musicKey.isNotEmpty) 'tmeLoginType': '$_loginType',
    };
  }

  String _cookieHeader() {
    if (!isLoggedIn) return '';
    final uin = _strMusicId.isNotEmpty ? _strMusicId : '$_musicId';
    return 'uin=$uin; qqmusic_uin=$uin; qqmusic_key=$_musicKey; qm_keyst=$_musicKey; '
        '${_encryptUin.isNotEmpty ? 'euin=$_encryptUin; ' : ''}';
  }

  Future<Map<String, dynamic>> _cgiCall(
    String module,
    String method,
    Map<String, dynamic> param, {
    bool sign = false,
    Map<String, String>? customComm,
    bool useDesktopComm = false,
    bool useAndroidComm = false,
  }) async {
    await ensureInitialized();
    final baseComm = useDesktopComm
        ? _desktopComm()
        : (useAndroidComm ? _androidComm() : _webComm());
    if (customComm != null) {
      baseComm.addAll(customComm);
    }
    final payload = {
      'comm': baseComm,
      'req_0': {
        'module': module,
        'method': method,
        'param': param,
      },
    };
    final bodyJson = jsonEncode(payload);
    final qp = <String, dynamic>{};
    if (sign) {
      qp['_'] = DateTime.now().millisecondsSinceEpoch.toString();
      qp['sign'] = qqZzcSign(bodyJson);
    }

    final cookieStr = _cookieHeader();
    final res = await _dio.post(
      sign
          ? 'https://u.y.qq.com/cgi-bin/musics.fcg'
          : 'https://u.y.qq.com/cgi-bin/musicu.fcg',
      queryParameters: qp,
      data: bodyJson,
      options: Options(
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Referer': 'https://y.qq.com/',
          'Origin': 'https://y.qq.com',
          'User-Agent': useAndroidComm
              ? 'QQMusic 20090008(android 13)'
              : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          if (cookieStr.isNotEmpty) 'Cookie': cookieStr,
        },
      ),
    );
    final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
    if (raw is! Map) {
      throw Exception('QQ Music 响应格式异常');
    }
    final req0 = raw['req_0'];
    if (req0 is! Map) {
      throw Exception('QQ Music 缺少 req_0 响应');
    }
    final code = (req0['code'] as num?)?.toInt() ?? 0;
    if (code != 0) {
      throw Exception('QQ Music 接口错误 ($code)');
    }
    final data = req0['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  // ---------------------------------------------------------------------------
  // Authentication (QQ QR / WeChat QR / Cookie)
  // ---------------------------------------------------------------------------

  Future<PlatformQrSession> createQqQrLogin() async {
    await _authCookieJar.deleteAll();
    final res = await _authDio.get<List<int>>(
      'https://ssl.ptlogin2.qq.com/ptqrshow',
      queryParameters: {
        'appid': '716027609',
        'e': '2',
        'l': 'M',
        's': '3',
        'd': '72',
        'v': '4',
        't': Random().nextDouble().toString(),
        'daid': '383',
        'pt_3rd_aid': '100497308',
      },
      options: Options(
        headers: {'Referer': 'https://xui.ptlogin2.qq.com/'},
        responseType: ResponseType.bytes,
      ),
    );
    final setCookies = res.headers['set-cookie'] ?? const [];
    var qrsig = _extractCookieValue(setCookies, 'qrsig');
    if (qrsig.isEmpty) {
      final jarCookies = await _authCookieJar.loadForRequest(
        Uri.parse('https://ssl.ptlogin2.qq.com/ptqrlogin'),
      );
      for (final c in jarCookies) {
        if (c.name == 'qrsig' && c.value.isNotEmpty) {
          qrsig = c.value;
          break;
        }
      }
    }
    if (qrsig.isEmpty || res.data == null) {
      throw Exception('获取 QQ 登录二维码失败');
    }
    return PlatformQrSession(
      platform: MusicPlatform.qq,
      key: qrsig,
      imageBytes: res.data!,
      modeLabel: 'QQ 扫码登录',
    );
  }

  Future<QrCheckResult> pollQqQrLogin(String qrsig) async {
    final ptUri = Uri.parse('https://ssl.ptlogin2.qq.com/ptqrlogin');
    final existing = await _authCookieJar.loadForRequest(ptUri);
    if (!existing.any((c) => c.name == 'qrsig' && c.value == qrsig)) {
      await _authCookieJar.saveFromResponse(ptUri, [
        Cookie('qrsig', qrsig)
          ..domain = '.ptlogin2.qq.com'
          ..path = '/',
      ]);
    }
    final res = await _authDio.getUri<String>(
      ptUri.replace(
        queryParameters: {
          'u1': 'https://graph.qq.com/oauth2.0/login_jump',
          'ptqrtoken': '${qqHash33(qrsig)}',
          'ptredirect': '0',
          'h': '1',
          't': '1',
          'g': '1',
          'from_ui': '1',
          'ptlang': '2052',
          'action': '0-0-${DateTime.now().millisecondsSinceEpoch}',
          'js_ver': '20102616',
          'js_type': '1',
          'pt_uistyle': '40',
          'aid': '716027609',
          'daid': '383',
          'pt_3rd_aid': '100497308',
          'has_onekey': '1',
        },
      ),
      options: Options(
        headers: {'Referer': 'https://xui.ptlogin2.qq.com/'},
        responseType: ResponseType.plain,
      ),
    );
    final body = res.data ?? '';
    final cbMatch = RegExp(r'ptuiCB\((.*)\)').firstMatch(body);
    if (cbMatch == null) {
      return const QrCheckResult(
        state: QrLoginState.waitingScan,
        message: '等待手机 QQ 扫码…',
      );
    }
    final args = RegExp(r"'((?:\\.|[^'])*)'")
        .allMatches(cbMatch.group(1)!)
        .map((m) => m.group(1) ?? '')
        .toList();
    if (args.isEmpty) {
      return const QrCheckResult(
        state: QrLoginState.waitingScan,
        message: '等待手机 QQ 扫码…',
      );
    }
    final code = int.tryParse(args[0]) ?? 66;
    if (code == 65) {
      return const QrCheckResult(
        state: QrLoginState.expired,
        message: '二维码已过期，请刷新重试',
      );
    }
    if (code == 67) {
      return const QrCheckResult(
        state: QrLoginState.waitingConfirm,
        message: '已扫码，请在手机 QQ 上确认登录…',
      );
    }
    if (code == 68) {
      return const QrCheckResult(
        state: QrLoginState.expired,
        message: '已拒绝登录，请重新扫码',
      );
    }
    if (code != 0 || args.length < 3) {
      return const QrCheckResult(
        state: QrLoginState.waitingScan,
        message: '请使用手机 QQ 扫码登录',
      );
    }

    final jumpUrl = args[2].trim();
    if (jumpUrl.isEmpty) {
      throw Exception('解析 QQ 鉴权跳转地址失败');
    }

    // Collect valid cookies across ptqrlogin -> jumpUrl (check_sig) -> redirects
    // using the exact returned URL so ptsigx never gets corrupted or double-encoded.
    final collectedCookies = <String, String>{};
    mergeSetCookies(collectedCookies, res.headers['set-cookie'] ?? const []);

    var nextUri = Uri.tryParse(jumpUrl);
    for (var hop = 0; hop < 5 && nextUri != null; hop++) {
      final resp = await _authDio.getUri<String>(
        nextUri,
        options: Options(
          headers: {'Referer': 'https://xui.ptlogin2.qq.com/'},
          followRedirects: false,
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        ),
      );
      mergeSetCookies(collectedCookies, resp.headers['set-cookie'] ?? const []);
      await _syncJarCookies(
        Uri.parse('https://graph.qq.com/oauth2.0/authorize'),
        collectedCookies,
      );
      if ((collectedCookies['p_skey'] ?? '').isNotEmpty) {
        break;
      }
      final status = resp.statusCode ?? 200;
      if (status < 300 || status >= 400) break;
      final loc = (resp.headers.value('location') ?? '').trim();
      if (loc.isEmpty || loc == 'https://www.qq.com' || loc == 'https://www.qq.com/') {
        break;
      }
      final resolved = nextUri.resolve(loc);
      if (!resolved.host.endsWith('qq.com')) break;
      nextUri = resolved;
    }

    // Fallback: if jumpUrl used unexpected host/params, retry explicit check_sig with decoded ptsigx.
    if ((collectedCookies['p_skey'] ?? '').isEmpty) {
      final parsedJump = Uri.tryParse(jumpUrl);
      final sigx = parsedJump?.queryParameters['ptsigx'] ?? '';
      final uin = parsedJump?.queryParameters['uin'] ?? '';
      if (sigx.isNotEmpty && uin.isNotEmpty) {
        final fallbackResp = await _authDio.get<String>(
          'https://ssl.ptlogin2.graph.qq.com/check_sig',
          queryParameters: {
            'uin': uin,
            'pttype': '1',
            'service': 'ptqrlogin',
            'nodirect': '0',
            'ptsigx': sigx,
            's_url': 'https://graph.qq.com/oauth2.0/login_jump',
            'ptlang': '2052',
            'ptredirect': '100',
            'aid': '716027609',
            'daid': '383',
            'j_later': '0',
            'low_login_hour': '0',
            'regmaster': '0',
            'pt_login_type': '3',
            'pt_aid': '0',
            'pt_aaid': '16',
            'pt_light': '0',
            'pt_3rd_aid': '100497308',
          },
          options: Options(
            headers: {'Referer': 'https://xui.ptlogin2.qq.com/'},
            followRedirects: false,
            validateStatus: (_) => true,
            responseType: ResponseType.plain,
          ),
        );
        mergeSetCookies(
          collectedCookies,
          fallbackResp.headers['set-cookie'] ?? const [],
        );
        await _syncJarCookies(
          Uri.parse('https://graph.qq.com/oauth2.0/authorize'),
          collectedCookies,
        );
      }
    }

    final pSkey = collectedCookies['p_skey'] ?? '';
    if (pSkey.isEmpty) {
      final keys = collectedCookies.keys.join(',');
      throw Exception('获取 QQ p_skey 失败 (cookies: $keys)');
    }

    final cookieHeader = collectedCookies.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) => '${e.key}=${e.value}')
        .join('; ');
    final authRes = await _authDio.post<String>(
      'https://graph.qq.com/oauth2.0/authorize',
      data: {
        'response_type': 'code',
        'client_id': '100497308',
        'redirect_uri':
            'https://y.qq.com/portal/wx_redirect.html?login_type=1&surl=https://y.qq.com/',
        'scope': 'get_user_info,get_app_friends',
        'state': 'state',
        'switch': '',
        'from_ptlogin': '1',
        'src': '1',
        'update_auth': '1',
        'openapi': '1010_1030',
        'g_tk': '${qqHash33(pSkey, 5381)}',
        'auth_time': '${DateTime.now().millisecondsSinceEpoch}',
        'ui': _generateGuid(),
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
          'Origin': 'https://graph.qq.com',
          'Referer':
              'https://graph.qq.com/oauth2.0/show?which=Login&display=pc&response_type=code&client_id=100497308&redirect_uri=https%3A%2F%2Fy.qq.com%2Fportal%2Fwx_redirect.html%3Flogin_type%3D1%26surl%3Dhttps%3A%2F%2Fy.qq.com%2F&scope=get_user_info%2Cget_app_friends&state=state',
        },
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
      ),
    );
    final location = authRes.headers.value('location') ?? '';
    final authText = '$location\n${authRes.data ?? ''}';
    final oauthCode =
        RegExp(r'[?&#]code=([^&#"\x27\s]+)').firstMatch(authText)?.group(1) ??
            '';
    if (oauthCode.isEmpty) {
      throw Exception('获取 QQ OAuth code 失败');
    }

    final loginData = await _cgiCall(
      'QQConnectLogin.LoginServer',
      'QQLogin',
      {'code': oauthCode},
      customComm: {'tmeLoginType': '2'},
      useAndroidComm: true,
    );
    await _applyCredentialMap(loginData, defaultLoginType: 2);
    final profile = await fetchUserProfile();
    return QrCheckResult(
      state: QrLoginState.success,
      message: 'QQ 音乐登录成功',
      nickname: profile?.nickname,
      avatarUrl: profile?.avatarUrl,
    );
  }

  Future<PlatformQrSession> createWechatQrLogin() async {
    final res = await _authDio.get<String>(
      'https://open.weixin.qq.com/connect/qrconnect',
      queryParameters: {
        'appid': 'wx48db31d50e334801',
        'redirect_uri':
            'https://y.qq.com/portal/wx_redirect.html?login_type=2&surl=https://y.qq.com/',
        'response_type': 'code',
        'scope': 'snsapi_login',
        'state': 'STATE',
        'href':
            'https://y.qq.com/mediastyle/music_v17/src/css/popup_wechat.css#wechat_redirect',
      },
      options: Options(responseType: ResponseType.plain),
    );
    final uuid = RegExp(r'/connect/qrcode/([^"\x27>]+)')
            .firstMatch(res.data ?? '')
            ?.group(1) ??
        '';
    if (uuid.isEmpty) {
      throw Exception('获取微信登录二维码失败');
    }
    final qrRes = await _authDio.get<List<int>>(
      'https://open.weixin.qq.com/connect/qrcode/$uuid',
      options: Options(
        headers: {'Referer': 'https://open.weixin.qq.com/connect/qrconnect'},
        responseType: ResponseType.bytes,
      ),
    );
    return PlatformQrSession(
      platform: MusicPlatform.qq,
      key: uuid,
      imageBytes: qrRes.data,
      modeLabel: '微信扫码登录',
    );
  }

  Future<QrCheckResult> pollWechatQrLogin(String uuid) async {
    final res = await _authDio.get<String>(
      'https://lp.open.weixin.qq.com/connect/l/qrconnect',
      queryParameters: {
        'uuid': uuid,
        '_': '${DateTime.now().millisecondsSinceEpoch}',
      },
      options: Options(
        headers: {'Referer': 'https://open.weixin.qq.com/'},
        receiveTimeout: const Duration(seconds: 30),
        responseType: ResponseType.plain,
      ),
    );
    final text = res.data ?? '';
    final m = RegExp(
      r"window\.wx_errcode=(\d+);window\.wx_code='([^']*)';",
    ).firstMatch(text);
    if (m == null) {
      return const QrCheckResult(
        state: QrLoginState.waitingScan,
        message: '请使用微信扫码登录 QQ 音乐…',
      );
    }
    final errCode = int.tryParse(m.group(1) ?? '408') ?? 408;
    if (errCode == 402 || errCode == 403) {
      return const QrCheckResult(
        state: QrLoginState.expired,
        message: '微信二维码已过期或已拒绝',
      );
    }
    if (errCode == 404) {
      return const QrCheckResult(
        state: QrLoginState.waitingConfirm,
        message: '已扫码，请在微信上确认登录…',
      );
    }
    if (errCode != 405) {
      return const QrCheckResult(
        state: QrLoginState.waitingScan,
        message: '请使用微信扫码登录 QQ 音乐…',
      );
    }
    final wxCode = m.group(2) ?? '';
    if (wxCode.isEmpty) {
      throw Exception('获取微信授权码失败');
    }
    final loginData = await _cgiCall(
      'music.login.LoginServer',
      'Login',
      {'code': wxCode, 'strAppid': 'wx48db31d50e334801'},
      customComm: {'tmeLoginType': '1'},
      useAndroidComm: true,
    );
    await _applyCredentialMap(loginData, defaultLoginType: 1);
    final profile = await fetchUserProfile();
    return QrCheckResult(
      state: QrLoginState.success,
      message: 'QQ 音乐微信登录成功',
      nickname: profile?.nickname,
      avatarUrl: profile?.avatarUrl,
    );
  }

  Future<UserProfile?> loginWithCookie(String rawCookie) async {
    await ensureInitialized();
    final cookies = <String, String>{};
    for (final segment in rawCookie.split(';')) {
      final idx = segment.indexOf('=');
      if (idx <= 0) continue;
      cookies[segment.substring(0, idx).trim()] =
          segment.substring(idx + 1).trim();
    }
    final key = cookies['qqmusic_key'] ?? cookies['qm_keyst'] ?? '';
    final uinRaw = (cookies['uin'] ??
            cookies['qqmusic_uin'] ??
            cookies['wxuin'] ??
            cookies['p_uin'] ??
            cookies['musicid'] ??
            '')
        .replaceFirst(RegExp(r'^[oO]0*'), '');
    final uid = int.tryParse(uinRaw) ?? 0;
    if (key.isEmpty || uid <= 0) {
      throw Exception('Cookie 中缺少 qqmusic_key/qm_keyst 或 uin');
    }
    _musicId = uid;
    _strMusicId = '$uid';
    _musicKey = key;
    _encryptUin = cookies['euin'] ?? cookies['encryptUin'] ?? '';
    _loginType = key.startsWith('W_X') ? 1 : 2;
    await _saveSession();
    final profile = await fetchUserProfile();
    if (profile == null) {
      await logout();
      throw Exception('Cookie 已失效或无法获取用户信息');
    }
    return profile;
  }

  Future<void> _applyCredentialMap(
    Map<String, dynamic> map, {
    int defaultLoginType = 2,
  }) async {
    _musicId = (map['musicid'] as num?)?.toInt() ??
        int.tryParse(map['str_musicid']?.toString() ?? '') ??
        0;
    _strMusicId = map['str_musicid']?.toString() ??
        (_musicId > 0 ? '$_musicId' : '');
    _musicKey = map['musickey']?.toString() ?? '';
    _encryptUin = map['encryptUin']?.toString() ?? '';
    _loginType = (map['loginType'] as num?)?.toInt() ??
        (_musicKey.startsWith('W_X') ? 1 : defaultLoginType);
    await _saveSession();
  }

  Future<UserProfile?> fetchUserProfile() async {
    await ensureInitialized();
    if (!isLoggedIn) return null;
    try {
      final vipData = await _cgiCall(
        'VipLogin.VipLoginInter',
        'vip_login_base',
        {},
      );
      if (vipData['identity'] is Map) {
        final identity = vipData['identity'] as Map;
        _vipType = ((identity['HugeVip'] as num?)?.toInt() ?? 0) > 0 ||
                ((identity['MusicPackage'] as num?)?.toInt() ?? 0) > 0 ||
                ((identity['GreenVip'] as num?)?.toInt() ?? 0) > 0
            ? 1
            : 0;
      }
      if (_encryptUin.isEmpty && vipData['str_musicid'] != null) {
        _strMusicId = vipData['str_musicid'].toString();
      }
      try {
        final userInfo = await _cgiCall(
          'music.UserInfo.userInfoServer',
          'GetLoginUserInfo',
          {},
        );
        final info = userInfo['info'] as Map?;
        if (info != null) {
          final nick = (info['nick'] ?? '').toString().trim();
          final logo = (info['logo'] ?? '').toString().trim();
          if (nick.isNotEmpty) _nickname = nick;
          if (logo.isNotEmpty) {
            _avatarUrl = logo.replaceFirst('http://', 'https://');
          }
        }
      } catch (_) {}

      if ((_nickname.isEmpty || _avatarUrl.isEmpty) && _encryptUin.isNotEmpty) {
        final hp = await _cgiCall(
          'music.UnifiedHomepage.UnifiedHomepageSrv',
          'GetHomepageHeader',
          {'uin': _encryptUin, 'IsQueryTabDetail': 1},
        );
        final base = (hp['Base'] ?? hp['Info']) as Map?;
        if (base != null) {
          final name = (base['Name'] ?? base['NickName'] ?? '').toString().trim();
          final avatar = (base['Avatar'] ?? base['HeadUrl'] ?? '').toString().trim();
          if (_nickname.isEmpty && name.isNotEmpty) _nickname = name;
          if (_avatarUrl.isEmpty && avatar.isNotEmpty) {
            _avatarUrl = avatar.replaceFirst('http://', 'https://');
          }
        }
      }
    } catch (_) {}

    if (_avatarUrl.isEmpty && _musicId > 0) {
      _avatarUrl = 'https://q1.qlogo.cn/g?b=qq&nk=$_musicId&s=140';
    }
    if (_nickname.isEmpty && _musicId > 0) {
      _nickname = 'QQ用户$_musicId';
    }
    await _saveSession();
    return cachedProfile;
  }

  // ---------------------------------------------------------------------------
  // Discovery / Browse / Recommendations
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getRecommendPlaylists({int limit = 15}) async {
    final data = await _cgiCall(
      'music.playlist.PlaylistSquare',
      'GetRecommendFeed',
      {'From': 0, 'Size': limit},
    );
    final rawList = data['List'] as List<dynamic>? ?? const [];
    final result = <PlaylistItem>[];
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final pl = entry['Playlist'] as Map? ?? entry;
      final basic = pl['basic'] as Map? ?? pl;
      final tid = _asInt(basic['tid'] ?? basic['id'] ?? basic['dissid']);
      if (tid <= 0) continue;
      final coverMap = basic['cover'] as Map?;
      final creatorMap = basic['creator'] as Map?;
      final coverUrl = (coverMap?['default_url'] ??
              basic['picurl'] ??
              basic['cover'] ??
              '')
          .toString()
          .replaceFirst('http://', 'https://');
      result.add(
        PlaylistItem(
          id: tid,
          sourceId: '$tid',
          dirId: _asInt(basic['dirid'] ?? basic['dirId']),
          name: _cleanHtml(basic['title']?.toString() ?? 'QQ 推荐歌单'),
          coverImgUrl: coverUrl,
          description: _cleanHtml(basic['desc']?.toString() ?? ''),
          trackCount: _asInt(basic['song_cnt'] ?? basic['songnum']),
          playCount: _asInt(basic['play_cnt'] ?? basic['listennum']),
          creatorName: creatorMap?['nick']?.toString() ?? '',
          platform: MusicPlatform.qq,
        ),
      );
    }
    return result;
  }

  Future<List<SongItem>> getDailyRecommendSongs() async {
    if (isLoggedIn) {
      try {
        final data = await _cgiCall(
          'music.radioProxy.MbTrackRadioSvr',
          'get_radio_track',
          {'id': 99, 'num': 20, 'from': 0, 'scene': 0, 'song_ids': []},
        );
        final tracks = (data['tracks'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(_parseSong)
            .where((s) => s.hasIdentity)
            .toList();
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {}
    }

    try {
      final data = await _cgiCall(
        'music.recommend.TrackRelationServer',
        'GetRadarSong',
        {'Page': 1, 'ReqType': 0, 'FavSongs': [], 'EntranceSongs': []},
      );
      final vecSongs = data['VecSongs'] as List<dynamic>? ?? const [];
      final tracks = <SongItem>[];
      for (final item in vecSongs) {
        if (item is Map && item['Track'] is Map<String, dynamic>) {
          final parsed = _parseSong(item['Track'] as Map<String, dynamic>);
          if (parsed.hasIdentity) tracks.add(parsed);
        }
      }
      if (tracks.isNotEmpty) return tracks;
    } catch (_) {}

    // Fallback to QQ Hot Songs chart (topId: 26)
    final top = await getPlaylistDetail(
      const MediaTarget(
        platform: MusicPlatform.qq,
        id: 26,
        title: 'QQ音乐热歌榜',
        isChart: true,
      ),
    );
    return top.tracks.take(20).toList();
  }

  Future<List<PlaylistItem>> getTopLists() async {
    final data = await _cgiCall('music.musicToplist.Toplist', 'GetAll', {});
    final groups = data['group'] as List<dynamic>? ?? const [];
    final lists = <PlaylistItem>[];
    for (final group in groups) {
      if (group is! Map) continue;
      final toplists = group['toplist'] as List<dynamic>? ?? const [];
      for (final top in toplists) {
        if (top is! Map) continue;
        final topId = _asInt(top['topId']);
        if (topId <= 0) continue;
        final cover = (top['frontPicUrl'] ?? top['headPicUrl'] ?? '')
            .toString()
            .replaceFirst('http://', 'https://');
        lists.add(
          PlaylistItem(
            id: topId,
            sourceId: '$topId',
            name: (top['title'] ?? top['titleDetail'] ?? '排行榜').toString(),
            coverImgUrl: cover,
            description: (top['intro'] ?? top['titleSub'] ?? '').toString(),
            trackCount: _asInt(top['totalNum']),
            playCount: _asInt(top['listenNum']),
            platform: MusicPlatform.qq,
            isChart: true,
          ),
        );
      }
    }
    return lists;
  }

  // ---------------------------------------------------------------------------
  // User Library & Playlist Operations
  // ---------------------------------------------------------------------------

  Future<List<PlaylistItem>> getUserPlaylists() async {
    await ensureInitialized();
    if (!isLoggedIn) return [];

    final created = <PlaylistItem>[];
    try {
      final data = await _cgiCall(
        'music.musicasset.PlaylistBaseRead',
        'GetPlaylistByUin',
        {'uin': '$_musicId'},
      );
      final rawList = data['v_playlist'] as List<dynamic>? ?? const [];
      for (final entry in rawList) {
        if (entry is! Map) continue;
        final dirId = _asInt(entry['dirId'] ?? entry['dirid']);
        final tid = _asInt(entry['tid'] ?? entry['id'] ?? entry['dissid']);
        final dirShow = _asInt(entry['dirShow'], 1);
        if (dirShow == 0 && dirId != 201) continue;
        final rawName =
            (entry['dirName'] ?? entry['title'] ?? '未命名歌单').toString();
        final isLiked = dirId == 201 || rawName == '我喜欢';
        final cover = (entry['bigpicUrl'] ??
                entry['picUrl'] ??
                entry['albumPicUrl'] ??
                '')
            .toString()
            .replaceFirst('http://', 'https://');
        created.add(
          PlaylistItem(
            id: tid > 0 ? tid : (isLiked ? 201 : dirId),
            sourceId: '${tid > 0 ? tid : dirId}',
            dirId: dirId,
            name: isLiked ? '我喜欢的音乐' : rawName,
            coverImgUrl: cover,
            description: (entry['desc'] ?? '').toString(),
            trackCount: _asInt(entry['songNum'] ?? entry['songnum']),
            playCount: _asInt(entry['play_cnt']),
            creatorName: entry['nick']?.toString() ?? _nickname,
            creatorUserId: _musicId,
            platform: MusicPlatform.qq,
            isLikedPlaylist: isLiked,
            isSubscribed: false,
          ),
        );
      }
    } catch (_) {}

    if (!created.any((p) => p.isLikedPlaylist)) {
      created.insert(
        0,
        PlaylistItem(
          id: 201,
          sourceId: '201',
          dirId: 201,
          name: '我喜欢的音乐',
          coverImgUrl: '',
          creatorName: _nickname,
          creatorUserId: _musicId,
          platform: MusicPlatform.qq,
          isLikedPlaylist: true,
        ),
      );
    }

    final subscribed = <PlaylistItem>[];
    if (_encryptUin.isNotEmpty) {
      try {
        final favData = await _cgiCall(
          'music.musicasset.PlaylistFavRead',
          'CgiGetPlaylistFavInfo',
          {'uin': _encryptUin, 'offset': 0, 'size': 100},
        );
        final rawFav = (favData['v_list'] ??
                favData['v_playlist'] ??
                favData['playlists']) as List<dynamic>? ??
            const [];
        for (final entry in rawFav) {
          if (entry is! Map) continue;
          final tid = _asInt(entry['tid'] ?? entry['dissId'] ?? entry['id']);
          if (tid <= 0) continue;
          if (created.any((c) => c.id == tid)) continue;
          final cover = (entry['bigpicUrl'] ??
                  entry['picUrl'] ??
                  entry['logo'] ??
                  entry['albumPicUrl'] ??
                  '')
              .toString()
              .replaceFirst('http://', 'https://');
          subscribed.add(
            PlaylistItem(
              id: tid,
              sourceId: '$tid',
              dirId: _asInt(entry['dirId'] ?? entry['dirid']),
              name: (entry['dirName'] ??
                      entry['dissName'] ??
                      entry['title'] ??
                      '收藏歌单')
                  .toString(),
              coverImgUrl: cover,
              trackCount: _asInt(entry['songNum'] ?? entry['songnum']),
              creatorName: entry['nickname']?.toString() ?? '',
              creatorUserId: _asInt(entry['uin']),
              platform: MusicPlatform.qq,
              isSubscribed: true,
            ),
          );
        }
      } catch (_) {}
    }

    return [...created, ...subscribed];
  }

  Future<List<AlbumItem>> getSubscribedAlbums() async {
    await ensureInitialized();
    if (!isLoggedIn || _encryptUin.isEmpty) return [];
    try {
      final data = await _cgiCall(
        'music.musicasset.AlbumFavRead',
        'CgiGetAlbumFavInfo',
        {'euin': _encryptUin, 'offset': 0, 'size': 100},
      );
      final raw = (data['v_list'] ?? data['v_album'] ?? data['albums'])
              as List<dynamic>? ??
          const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(_parseAlbum)
          .where((a) => a.hasIdentity)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<Set<String>> getLikedSongKeys() async {
    await ensureInitialized();
    if (!isLoggedIn || _encryptUin.isEmpty) return {};
    try {
      final detail = await getPlaylistDetail(
        const MediaTarget(
          platform: MusicPlatform.qq,
          id: 201,
          dirId: 201,
          title: '我喜欢的音乐',
          isLikedPlaylist: true,
        ),
      );
      return detail.tracks.map((s) => s.uniqueKey).toSet();
    } catch (_) {
      return {};
    }
  }

  Future<PlaylistDetailResult> getPlaylistDetail(MediaTarget target) async {
    if (target.isChart) {
      final data = await _cgiCall(
        'music.musicToplist.Toplist',
        'GetDetail',
        {'topId': target.id, 'offset': 0, 'num': 200, 'withTags': true},
      );
      final info = data['data'] as Map<String, dynamic>? ?? {};
      final tracks = (data['songInfoList'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseSong)
          .where((s) => s.hasIdentity)
          .toList();
      final cover = (info['frontPicUrl'] ??
              info['headPicUrl'] ??
              target.coverUrl ??
              '')
          .toString()
          .replaceFirst('http://', 'https://');
      return PlaylistDetailResult(
        playlist: PlaylistItem(
          id: target.id,
          sourceId: '${target.id}',
          name: (info['title'] ?? target.title ?? 'QQ 排行榜').toString(),
          coverImgUrl: cover,
          description: (info['intro'] ?? '').toString(),
          trackCount: tracks.length,
          playCount: _asInt(info['listenNum']),
          platform: MusicPlatform.qq,
          isChart: true,
        ),
        tracks: tracks,
      );
    }

    final allSongs = <SongItem>[];
    Map<String, dynamic>? dirInfo;
    var offset = 0;
    const pageSize = 200;

    for (var page = 0; page < 15; page++) {
      final param = <String, dynamic>{
        'disstid': target.isLikedPlaylist ? 0 : target.id,
        'dirid': target.isLikedPlaylist ? 201 : target.dirId,
        'tag': 1,
        'song_begin': offset,
        'song_num': pageSize,
        'userinfo': 1,
        'orderlist': 1,
        'onlysonglist': 0,
      };
      if (target.isLikedPlaylist && _encryptUin.isNotEmpty) {
        param['enc_host_uin'] = _encryptUin;
      }

      final data = await _cgiCall(
        'music.srfDissInfo.DissInfo',
        'CgiGetDiss',
        param,
      );
      dirInfo ??= data['dirinfo'] as Map<String, dynamic>?;
      final batch = (data['songlist'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(_parseSong)
          .where((s) => s.hasIdentity)
          .toList();
      allSongs.addAll(batch);
      final totalNum = _asInt(data['total_song_num']);
      final hasMore = _asInt(data['hasmore']) != 0;
      offset += batch.length;
      if (batch.isEmpty ||
          (!hasMore && (totalNum == 0 || allSongs.length >= totalNum))) {
        break;
      }
    }

    final creator = dirInfo?['creator'] as Map?;
    final rawName =
        (dirInfo?['title'] ?? target.title ?? 'QQ 歌单').toString();
    final cover = (dirInfo?['picurl'] ??
            (allSongs.isNotEmpty ? allSongs.first.coverUrl : '') ??
            target.coverUrl ??
            '')
        .toString()
        .replaceFirst('http://', 'https://');
    return PlaylistDetailResult(
      playlist: PlaylistItem(
        id: target.id,
        sourceId: target.sourceId ?? '${target.id}',
        dirId: target.dirId,
        name: target.isLikedPlaylist ? '我喜欢的音乐' : _cleanHtml(rawName),
        coverImgUrl: cover,
        description: _cleanHtml(dirInfo?['desc']?.toString() ?? ''),
        trackCount: allSongs.length,
        playCount: _asInt(dirInfo?['listennum']),
        creatorName: creator?['nick']?.toString() ?? '',
        creatorUserId: _asInt(creator?['musicid']),
        platform: MusicPlatform.qq,
        isLikedPlaylist: target.isLikedPlaylist,
      ),
      tracks: allSongs,
    );
  }

  Future<({bool ok, String? error})> likeSong(
    SongItem song, {
    required bool like,
  }) async {
    if (!isLoggedIn) {
      return (ok: false, error: '请先登录 QQ 音乐账号');
    }
    return manipulatePlaylistTracks(
      playlist: const PlaylistItem(
        id: 201,
        dirId: 201,
        name: '我喜欢的音乐',
        coverImgUrl: '',
        platform: MusicPlatform.qq,
        isLikedPlaylist: true,
      ),
      songs: [song],
      add: like,
    );
  }

  /// Adds somebody else's playlist to the account, or takes it off again.
  Future<({bool ok, String? error})> setPlaylistSaved(
    int playlistId, {
    required bool saved,
  }) async {
    if (!isLoggedIn) {
      return (ok: false, error: '请先登录 QQ 音乐账号');
    }
    try {
      final data = await _cgiCall(
        'music.musicasset.PlaylistFavWrite',
        saved ? 'FavPlaylist' : 'CancelFavPlaylist',
        {
          'uin': '$_musicId',
          'v_playlistId': [playlistId],
        },
      );
      final ret = _asInt(data['retCode'], -1);
      if (ret == 0) return (ok: true, error: null);
      return (ok: false, error: 'QQ 音乐操作失败 ($ret)');
    } catch (e) {
      return (ok: false, error: 'QQ 音乐操作失败: $e');
    }
  }

  Future<({int id, int type})?> _writableSong(SongItem song) async {
    var songId = song.id;
    var songType = song.songType;
    if (songId <= 0 && (song.sourceId?.isNotEmpty ?? false)) {
      try {
        final detail = await _cgiCall(
          'music.pf_song_detail_svr',
          'get_song_detail_yqq',
          {'song_mid': song.sourceId},
        );
        final track = detail['track_info'] as Map?;
        songId = _asInt(track?['id']);
        songType = _asInt(track?['type']);
      } catch (_) {}
    }
    if (songId <= 0) return null;
    return (id: songId, type: songType == 1 ? 0 : songType);
  }

  Future<({bool ok, String? error})> manipulatePlaylistTracks({
    required PlaylistItem playlist,
    required List<SongItem> songs,
    required bool add,
  }) async {
    if (!isLoggedIn) {
      return (ok: false, error: '请先登录 QQ 音乐账号');
    }
    final entries = [
      for (final song in songs) await _writableSong(song),
    ].nonNulls;
    if (entries.isEmpty) {
      return (ok: false, error: '缺少 QQ 音乐歌曲 ID');
    }
    try {
      final data = await _cgiCall(
        'music.musicasset.PlaylistDetailWrite',
        add ? 'AddSonglist' : 'DelSonglist',
        {
          'dirId': playlist.isLikedPlaylist ? 201 : playlist.dirId,
          'tid': playlist.isLikedPlaylist ? 0 : playlist.id,
          'bFmtUtf8': true,
          'v_songInfo': [
            for (final e in entries) {'songId': e.id, 'songType': e.type},
          ],
        },
      );
      final ret = _asInt(data['retCode'], -1);
      if (ret == 0) {
        return (ok: true, error: null);
      }
      return (ok: false, error: 'QQ 音乐操作失败 ($ret)');
    } catch (e) {
      return (ok: false, error: 'QQ 音乐操作失败: $e');
    }
  }

  Future<({bool ok, PlaylistItem? playlist, String? error})> createPlaylist(
    String name,
  ) async {
    if (!isLoggedIn) {
      return (ok: false, playlist: null, error: '请先登录 QQ 音乐账号');
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      return (ok: false, playlist: null, error: '歌单名称不能为空');
    }
    try {
      final data = await _cgiCall(
        'music.musicasset.PlaylistBaseWrite',
        'AddPlaylist',
        {'dirName': trimmed},
      );
      final ret = _asInt(data['retCode'], -1);
      if (ret == 0) {
        final result = data['result'] as Map? ?? {};
        final tid = _asInt(result['tid']);
        final dirId = _asInt(result['dirId']);
        return (
          ok: true,
          playlist: PlaylistItem(
            id: tid > 0 ? tid : dirId,
            sourceId: '${tid > 0 ? tid : dirId}',
            dirId: dirId,
            name: result['dirName']?.toString() ?? trimmed,
            coverImgUrl: '',
            creatorName: _nickname,
            creatorUserId: _musicId,
            platform: MusicPlatform.qq,
          ),
          error: null,
        );
      }
      return (ok: false, playlist: null, error: '创建 QQ 歌单失败 ($ret)');
    } catch (e) {
      return (ok: false, playlist: null, error: '创建 QQ 歌单异常: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Album & Artist Detail
  // ---------------------------------------------------------------------------

  Future<AlbumDetailResult> getAlbumDetail(MediaTarget target) async {
    final idOrMidParam = (target.sourceId?.isNotEmpty ?? false)
        ? {'albumMId': target.sourceId!}
        : {'albumId': target.id};
    final songParamKey = (target.sourceId?.isNotEmpty ?? false)
        ? {'albumMid': target.sourceId!}
        : {'albumId': target.id};

    final results = await Future.wait([
      _cgiCall('music.musichallAlbum.AlbumInfoServer', 'GetAlbumDetail', idOrMidParam)
          .catchError((_) => <String, dynamic>{}),
      _cgiCall(
        'music.musichallAlbum.AlbumSongList',
        'GetAlbumSongList',
        {...songParamKey, 'begin': 0, 'num': 100},
      ),
    ]);

    final infoData = results[0];
    final songData = results[1];
    final basic = infoData['basicInfo'] as Map<String, dynamic>? ?? {};
    final company = infoData['company'] as Map<String, dynamic>? ?? {};
    final singersRaw =
        (infoData['singer']?['singerList'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(_parseSinger)
            .toList();

    final songListRaw = songData['songList'] as List<dynamic>? ?? const [];
    final tracks = <SongItem>[];
    for (final entry in songListRaw) {
      if (entry is Map && entry['songInfo'] is Map<String, dynamic>) {
        tracks.add(_parseSong(entry['songInfo'] as Map<String, dynamic>));
      } else if (entry is Map<String, dynamic>) {
        tracks.add(_parseSong(entry));
      }
    }

    final albMid = (basic['albumMid'] ??
            songData['albumMid'] ??
            target.sourceId ??
            (tracks.isNotEmpty ? tracks.first.album.sourceId : '') ??
            '')
        .toString();
    final pic = albMid.isNotEmpty
        ? _albumCoverUrl(albMid, size: 500)
        : (target.coverUrl ?? '');
    final albName = (basic['albumName'] ??
            (tracks.isNotEmpty ? tracks.first.album.name : null) ??
            target.title ??
            'QQ 音乐专辑')
        .toString();

    return AlbumDetailResult(
      album: AlbumItem(
        id: _asInt(basic['albumID'], target.id),
        sourceId: albMid,
        name: albName,
        picUrl: pic,
        artistName: singersRaw.isNotEmpty
            ? singersRaw.map((a) => a.name).join(' / ')
            : (tracks.isNotEmpty ? tracks.first.artistNames : ''),
        artists: singersRaw.isNotEmpty
            ? singersRaw
            : (tracks.isNotEmpty ? tracks.first.artists : const []),
        trackCount: _asInt(songData['totalNum'], tracks.length),
        publishTimeText: basic['publishDate']?.toString(),
        description: (basic['desc'] ?? '').toString().trim(),
        company: (company['name'] ?? '').toString().trim(),
        platform: MusicPlatform.qq,
      ),
      tracks: tracks,
    );
  }

  Future<ArtistDetailResult> getArtistDetail(MediaTarget target) async {
    final mid = target.sourceId?.trim() ?? '';
    if (mid.isEmpty) {
      return ArtistDetailResult(
        artist: ArtistItem(
          id: target.id,
          sourceId: target.sourceId,
          name: target.title ?? 'QQ 音乐艺人',
          picUrl: target.coverUrl,
          platform: MusicPlatform.qq,
        ),
        hotSongs: const [],
        albums: const [],
      );
    }

    final results = await Future.wait([
      _cgiCall(
        'musichall.song_list_server',
        'GetSingerSongList',
        {'singerMid': mid, 'order': 1, 'number': 50, 'begin': 0},
      ).catchError((_) => <String, dynamic>{}),
      _cgiCall(
        'music.musichallAlbum.AlbumListServer',
        'GetAlbumList',
        {'singerMid': mid, 'order': 1, 'number': 30, 'begin': 0},
      ).catchError((_) => <String, dynamic>{}),
      _cgiCall(
        'music.musichallSinger.SingerInfoInter',
        'GetSingerDetail',
        {
          'singer_mids': [mid],
          'wiki_singer': 1,
          'ex_singer': 1,
          'pic': 1,
        },
      ).catchError((_) => <String, dynamic>{}),
    ]);

    final songData = results[0];
    final albumData = results[1];
    final descData = results[2];

    final hotSongs = <SongItem>[];
    for (final entry in (songData['songList'] as List<dynamic>? ?? const [])) {
      if (entry is Map && entry['songInfo'] is Map<String, dynamic>) {
        hotSongs.add(_parseSong(entry['songInfo'] as Map<String, dynamic>));
      }
    }

    final albums = (albumData['albumList'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(_parseAlbum)
        .toList();

    final singerList = descData['singer_list'] as List<dynamic>? ?? const [];
    final detail = singerList.isNotEmpty && singerList.first is Map
        ? singerList.first as Map
        : const <String, dynamic>{};
    final basicInfo = detail['basic_info'] as Map? ?? {};
    final exInfo = detail['ex_info'] as Map? ?? {};
    final picInfo = detail['pic_info'] as Map? ?? {};

    final singerName = (basicInfo['name'] ??
            target.title ??
            (hotSongs.isNotEmpty && hotSongs.first.artists.isNotEmpty
                ? hotSongs.first.artists.first.name
                : 'QQ 音乐艺人'))
        .toString();
    final briefDesc = (exInfo['desc'] ?? '').toString().trim();
    final picUrl = (picInfo['big_pic'] ??
            picInfo['mid_pic'] ??
            picInfo['small_pic'] ??
            target.coverUrl ??
            _singerCoverUrl(mid, size: 500))
        .toString()
        .replaceFirst('http://', 'https://');

    return ArtistDetailResult(
      artist: ArtistItem(
        id: _asInt(basicInfo['singer_id'], target.id),
        sourceId: mid,
        name: singerName,
        picUrl: picUrl,
        briefDesc: briefDesc,
        musicSize: _asInt(songData['totalNum'], hotSongs.length),
        albumSize: _asInt(albumData['total'], albums.length),
        platform: MusicPlatform.qq,
      ),
      hotSongs: hotSongs,
      albums: albums,
      introductions: briefDesc.isNotEmpty
          ? [ArtistIntroSection(title: '艺人简介', text: briefDesc)]
          : const [],
    );
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  Future<List<HotSearchItem>> getHotSearches() async {
    final out = <HotSearchItem>[];
    final seen = <String>{};

    void addItem(
      String word, {
      String desc = '',
      int score = 0,
      String cover = '',
    }) {
      final clean = _cleanHtml(word).trim();
      if (clean.isEmpty || !seen.add(clean.toLowerCase())) return;
      out.add(
        HotSearchItem(
          keyword: clean,
          description: _cleanHtml(desc).trim(),
          score: score,
          coverUrl: cover.trim().replaceFirst('http://', 'https://'),
          platform: MusicPlatform.qq,
        ),
      );
    }

    try {
      final data = await _cgiCall(
        'music.musicsearch.HotkeyService',
        'GetHotkeyForQQMusicMobile',
        {
          'searchid': '${DateTime.now().millisecondsSinceEpoch}000',
          'remoteplace': 'txt.yqq.top',
          'from': 'yqqweb',
        },
      );
      final vec = data['vec_hotkey'] as List<dynamic>? ?? const [];
      for (final raw in vec) {
        if (raw is! Map) continue;
        final title = (raw['title'] ?? raw['query'] ?? '').toString();
        final desc = (raw['description'] ?? '').toString();
        final cover = (raw['cover_pic_url'] ?? raw['pic_url'] ?? '').toString();
        addItem(
          title,
          desc: desc,
          score: _asInt(raw['score']),
          cover: cover,
        );
      }
    } catch (_) {}

    if (out.isEmpty) {
      try {
        final res = await _dio.get(
          'https://c.y.qq.com/splcloud/fcgi-bin/gethotkey.fcg',
          queryParameters: const {
            'format': 'json',
            'inCharset': 'utf-8',
            'outCharset': 'utf-8',
          },
        );
        final raw = res.data is String ? jsonDecode(res.data as String) : res.data;
        if (raw is Map) {
          final hots = raw['data']?['hotkey'] as List<dynamic>? ?? const [];
          for (final item in hots) {
            if (item is Map) {
              addItem(
                (item['k'] ?? '').toString(),
                score: _asInt(item['n']),
              );
            }
          }
        }
      } catch (_) {}
    }

    return out.take(20).toList();
  }

  Future<List<SongItem>> searchSongs(String keywords, {int limit = 30}) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final data = await _cgiCall(
      'music.adaptor.SearchAdaptor',
      'do_search_v2',
      {
        'searchid': '${DateTime.now().millisecondsSinceEpoch}000',
        'search_type': 100,
        'page_num': limit,
        'query': trimmed,
        'page_id': 1,
        'highlight': 0,
        'grp': 1,
      },
    );
    final rawItems = (data['body']?['item_song']?['items'] as List<dynamic>?) ??
        (data['body']?['song']?['list'] as List<dynamic>?) ??
        const [];
    return rawItems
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
    final data = await _cgiCall(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicDesktop',
      {
        'searchid': '${DateTime.now().millisecondsSinceEpoch}000',
        'query': trimmed,
        'search_type': 3,
        'num_per_page': limit,
        'page_num': 1,
      },
      useDesktopComm: true,
    );
    final rawList =
        data['body']?['songlist']?['list'] as List<dynamic>? ?? const [];
    final out = <PlaylistItem>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = _asInt(item['dissid']);
      if (id <= 0) continue;
      final creator = item['creator'] as Map?;
      out.add(
        PlaylistItem(
          id: id,
          sourceId: '$id',
          name: _cleanHtml((item['dissname'] ?? '未命名歌单').toString()),
          coverImgUrl: (item['imgurl'] ?? '')
              .toString()
              .replaceFirst('http://', 'https://'),
          description: _cleanHtml((item['introduction'] ?? '').toString()),
          trackCount: _asInt(item['song_count']),
          playCount: _asInt(item['listennum']),
          creatorName: creator?['name']?.toString() ?? '',
          platform: MusicPlatform.qq,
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
    final data = await _cgiCall(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicDesktop',
      {
        'searchid': '${DateTime.now().millisecondsSinceEpoch}000',
        'query': trimmed,
        'search_type': 1,
        'num_per_page': limit,
        'page_num': 1,
      },
      useDesktopComm: true,
    );
    final rawList =
        data['body']?['singer']?['list'] as List<dynamic>? ?? const [];
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(_parseSinger)
        .where((a) => a.hasIdentity)
        .toList();
  }

  Future<List<AlbumItem>> searchAlbums(
    String keywords, {
    int limit = 16,
  }) async {
    final trimmed = keywords.trim();
    if (trimmed.isEmpty) return [];
    final data = await _cgiCall(
      'music.search.SearchCgiService',
      'DoSearchForQQMusicDesktop',
      {
        'searchid': '${DateTime.now().millisecondsSinceEpoch}000',
        'query': trimmed,
        'search_type': 2,
        'num_per_page': limit,
        'page_num': 1,
      },
      useDesktopComm: true,
    );
    final rawList =
        data['body']?['album']?['list'] as List<dynamic>? ?? const [];
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(_parseAlbum)
        .where((a) => a.hasIdentity)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Stream URL & Lyrics
  // ---------------------------------------------------------------------------

  Future<SongUrlInfo?> getSongUrlInfo(
    SongItem song, {
    AudioQuality quality = AudioQuality.lossless,
  }) async {
    final mid = song.sourceId?.trim() ?? '';
    if (mid.isEmpty) return null;
    final mediaMid = (song.mediaMid?.isNotEmpty ?? false) ? song.mediaMid! : mid;

    final fileCandidates = switch (quality) {
      AudioQuality.hires || AudioQuality.lossless => [
          (prefix: 'F000', ext: '.flac', type: 'flac', br: 990000, sr: 44100, level: 'lossless', isTrial: false),
          (prefix: 'M800', ext: '.mp3', type: 'mp3', br: 320000, sr: 44100, level: 'exhigh', isTrial: false),
          (prefix: 'M500', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'C400', ext: '.m4a', type: 'm4a', br: 96000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'RS02', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: true),
        ],
      AudioQuality.exhigh => [
          (prefix: 'M800', ext: '.mp3', type: 'mp3', br: 320000, sr: 44100, level: 'exhigh', isTrial: false),
          (prefix: 'M500', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'C400', ext: '.m4a', type: 'm4a', br: 96000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'RS02', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: true),
        ],
      AudioQuality.standard => [
          (prefix: 'M500', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'C400', ext: '.m4a', type: 'm4a', br: 96000, sr: 44100, level: 'standard', isTrial: false),
          (prefix: 'RS02', ext: '.mp3', type: 'mp3', br: 128000, sr: 44100, level: 'standard', isTrial: true),
        ],
    };

    final filenames = fileCandidates
        .map((c) => '${c.prefix}${c.isTrial ? mid : mediaMid}${c.ext}')
        .toList();
    final data = await _cgiCall(
      'music.vkey.GetVkey',
      'UrlGetVkey',
      {
        'uin': _strMusicId.isNotEmpty ? _strMusicId : '0',
        'filename': filenames,
        'guid': _guid,
        'songmid': List.filled(filenames.length, mid),
        'songtype': List.filled(filenames.length, song.songType),
        'ctx': 0,
        'loginflag': 1,
        'platform': '20',
      },
      sign: true,
    );

    final sipRaw = data['sip'] as List<dynamic>? ?? const [];
    var host = 'https://isure.stream.qqmusic.qq.com/';
    for (final s in sipRaw) {
      final candidate = s.toString().trim();
      if (candidate.isNotEmpty) {
        host = candidate.replaceFirst('http://', 'https://');
        break;
      }
    }
    if (!host.endsWith('/')) host = '$host/';

    final midUrlInfo = data['midurlinfo'] as List<dynamic>? ?? const [];
    for (var i = 0; i < midUrlInfo.length && i < fileCandidates.length; i++) {
      final item = midUrlInfo[i];
      if (item is! Map) continue;
      final purl = item['purl']?.toString().trim() ?? '';
      if (purl.isEmpty) continue;
      final meta = fileCandidates[i];
      return SongUrlInfo(
        url: '$host$purl',
        type: meta.type,
        bitrate: meta.br,
        sampleRate: meta.sr,
        level: meta.level,
        headers: const {'Referer': 'https://y.qq.com/'},
        isTrial: meta.isTrial,
      );
    }
    return null;
  }

  Future<LyricResult> getLyric(SongItem song) async {
    final param = <String, dynamic>{
      'crypt': 0,
      'lrc_t': 0,
      'qrc': 0,
      'qrc_t': 0,
      'roma': 0,
      'trans': 1,
      'type': song.songType,
    };
    if (song.sourceId?.isNotEmpty ?? false) {
      param['songMid'] = song.sourceId!;
    } else if (song.id > 0) {
      param['songId'] = song.id;
    } else {
      return const LyricResult(lines: []);
    }

    final data = await _cgiCall(
      'music.musichallSong.PlayLyricInfo',
      'GetPlayLyricInfo',
      param,
    );
    final rawLrc = _decodeBase64Utf8(data['lyric']?.toString() ?? '');
    final rawTrans = _decodeBase64Utf8(data['trans']?.toString() ?? '');
    if (rawLrc.isEmpty) {
      return const LyricResult(lines: []);
    }
    return LyricResult(
      lines: LyricLine.parseLrc(rawLrc, tlyric: rawTrans.isEmpty ? null : rawTrans),
    );
  }

  // ---------------------------------------------------------------------------
  // Parsing Helpers
  // ---------------------------------------------------------------------------

  SongItem _parseSong(Map<String, dynamic> json) {
    final id = _asInt(json['id'] ?? json['songId']);
    final mid = (json['mid'] ?? json['songMid'] ?? '').toString().trim();
    final fileMap = json['file'] as Map? ?? {};
    final mediaMid = (fileMap['media_mid'] ?? mid).toString().trim();
    final payMap = json['pay'] as Map? ?? {};
    final payPlay = _asInt(payMap['pay_play']);
    final singersRaw = json['singer'] as List<dynamic>? ?? const [];
    final singers = singersRaw
        .whereType<Map<String, dynamic>>()
        .map(_parseSinger)
        .toList();

    final albumMap = json['album'] as Map<String, dynamic>?;
    final album = albumMap != null
        ? _parseAlbum(albumMap)
        : AlbumItem(
            id: 0,
            name: '未知专辑',
            picUrl: singers.isNotEmpty ? (singers.first.picUrl ?? '') : '',
            platform: MusicPlatform.qq,
          );

    return SongItem(
      id: id,
      name: _cleanHtml((json['name'] ?? json['title'] ?? '未知歌曲').toString()),
      artists: singers,
      album: album,
      duration: Duration(seconds: _asInt(json['interval'])),
      fee: payPlay > 0 ? 1 : 0,
      platform: MusicPlatform.qq,
      sourceId: mid,
      mediaMid: mediaMid,
      songType: _asInt(json['type']),
      qualityTag: _asInt(fileMap['size_hires']) > 0
          ? 'Hi-Res'
          : (_asInt(fileMap['size_flac']) > 0 ? '无损' : null),
    );
  }

  ArtistItem _parseSinger(Map<String, dynamic> json) {
    final id = _asInt(json['id'] ?? json['singerID'] ?? json['singerId']);
    final mid = (json['mid'] ??
            json['singerMID'] ??
            json['singerMid'] ??
            json['SingerMid'] ??
            '')
        .toString()
        .trim();
    final pic = (json['singerPic'] ?? json['pic'] ?? '').toString().trim();
    final resolvedPic = pic.isNotEmpty
        ? pic.replaceFirst('http://', 'https://')
        : (mid.isNotEmpty ? _singerCoverUrl(mid) : null);

    return ArtistItem(
      id: id,
      sourceId: mid,
      name: _cleanHtml(
        (json['name'] ?? json['singerName'] ?? json['title'] ?? '未知歌手')
            .toString(),
      ),
      picUrl: resolvedPic,
      musicSize: _asInt(json['songNum']),
      albumSize: _asInt(json['albumNum']),
      platform: MusicPlatform.qq,
    );
  }

  AlbumItem _parseAlbum(Map<String, dynamic> json) {
    final id = _asInt(json['id'] ?? json['albumID'] ?? json['albumId']);
    final mid = (json['mid'] ??
            json['albumMID'] ??
            json['albumMid'] ??
            json['albummid'] ??
            '')
        .toString()
        .trim();
    final rawSingers =
        (json['singer_list'] ?? json['singers']) as List<dynamic>? ?? const [];
    final singers = rawSingers
        .whereType<Map<String, dynamic>>()
        .map(_parseSinger)
        .toList();
    if (singers.isEmpty && (json['singerName']?.toString().isNotEmpty ?? false)) {
      singers.add(
        ArtistItem(
          id: _asInt(json['singerID']),
          sourceId: json['singerMID']?.toString(),
          name: _cleanHtml(json['singerName'].toString()),
          platform: MusicPlatform.qq,
        ),
      );
    }

    final rawPic = (json['albumPic'] ?? json['pic'] ?? '').toString().trim();
    final resolvedPic = rawPic.isNotEmpty
        ? rawPic.replaceFirst('http://', 'https://')
        : (mid.isNotEmpty ? _albumCoverUrl(mid) : '');

    return AlbumItem(
      id: id,
      sourceId: mid,
      name: _cleanHtml(
        (json['name'] ?? json['albumName'] ?? json['title'] ?? '未知专辑')
            .toString(),
      ),
      picUrl: resolvedPic,
      artistName: singers.isNotEmpty ? singers.map((s) => s.name).join(' / ') : '',
      artists: singers,
      trackCount: _asInt(json['song_count'] ?? json['songNum']),
      publishTimeText: (json['publicTime'] ??
              json['time_public'] ??
              json['publishDate'] ??
              '')
          .toString(),
      platform: MusicPlatform.qq,
    );
  }

  static String _albumCoverUrl(String mid, {int size = 300}) =>
      'https://y.gtimg.cn/music/photo_new/T002R${size}x${size}M000$mid.jpg';

  static String _singerCoverUrl(String mid, {int size = 300}) =>
      'https://y.gtimg.cn/music/photo_new/T001R${size}x${size}M000$mid.jpg';

  static String _cleanHtml(String s) =>
      s.replaceAll(RegExp(r'<[^>]*>'), '').trim();

  static String _decodeBase64Utf8(String b64) {
    if (b64.trim().isEmpty) return '';
    try {
      return utf8.decode(base64Decode(b64.trim()));
    } catch (_) {
      return b64;
    }
  }

  static int _asInt(dynamic v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? fallback;
    return fallback;
  }

  Future<void> _syncJarCookies(Uri uri, Map<String, String> target) async {
    final jarCookies = await _authCookieJar.loadForRequest(uri);
    for (final c in jarCookies) {
      if (c.value.isNotEmpty) {
        target[c.name] = c.value;
      }
    }
  }

  /// Merges `Set-Cookie` headers into [target] without allowing empty or
  /// expired deletion headers (`1970` / `Max-Age=0`) to clobber active keys.
  static void mergeSetCookies(
    Map<String, String> target,
    List<String> setCookies,
  ) {
    for (final line in setCookies) {
      final part = line.split(';').first;
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final name = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (value.isEmpty) continue;
      final lower = line.toLowerCase();
      if (lower.contains('1970') || lower.contains('max-age=0')) {
        continue;
      }
      target[name] = value;
    }
  }

  static Map<String, String> _collectCookies(List<String> setCookies) {
    final map = <String, String>{};
    mergeSetCookies(map, setCookies);
    return map;
  }

  static String _extractCookieValue(List<String> setCookies, String name) =>
      _collectCookies(setCookies)[name] ?? '';
}
