import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../models/music_models.dart';
import '../system/app_paths.dart';

/// Platform-specific web login metadata and URLs for embedded WebView login.
class WebLoginPlatformConfig {
  final MusicPlatform platform;
  final String title;
  final String desktopUrl;
  final String mobileUrl;
  final List<String> cookieCheckUrls;
  final String helperHint;

  const WebLoginPlatformConfig({
    required this.platform,
    required this.title,
    required this.desktopUrl,
    required this.mobileUrl,
    required this.cookieCheckUrls,
    required this.helperHint,
  });

  String initialUrl({required bool mobileMode}) =>
      mobileMode ? mobileUrl : desktopUrl;

  static WebLoginPlatformConfig forPlatform(MusicPlatform platform) {
    return switch (platform) {
      MusicPlatform.netease => const WebLoginPlatformConfig(
          platform: MusicPlatform.netease,
          title: '网易云音乐官方网页登录',
          desktopUrl: 'https://music.163.com/#/login',
          mobileUrl: 'https://music.163.com/m/',
          cookieCheckUrls: [
            'https://music.163.com',
            'https://y.music.163.com',
            'https://interface.music.163.com',
          ],
          helperHint:
              '在页面中点击登录，可使用手机号 + 短信验证码、密码或云盾滑块验证；登录完成后将自动读取凭证。',
        ),
      MusicPlatform.qq => const WebLoginPlatformConfig(
          platform: MusicPlatform.qq,
          title: 'QQ 音乐官方网页登录',
          desktopUrl: 'https://y.qq.com/portal/profile.html',
          mobileUrl: 'https://y.qq.com/portal/profile.html',
          cookieCheckUrls: [
            'https://y.qq.com',
            'https://u.y.qq.com',
            'https://c.y.qq.com',
            'https://ptlogin2.qq.com',
            'https://xui.ptlogin2.qq.com',
            'https://qq.com',
          ],
          helperHint:
              '点击右上角或弹窗登录（支持 QQ / 微信 / 手机号及安全滑块），登录成功后将自动导入。',
        ),
      MusicPlatform.kugou => const WebLoginPlatformConfig(
          platform: MusicPlatform.kugou,
          title: '酷狗音乐官方网页登录',
          desktopUrl: 'https://www.kugou.com/',
          mobileUrl: 'https://m.kugou.com/',
          cookieCheckUrls: [
            'https://www.kugou.com',
            'https://m.kugou.com',
            'https://h5.kugou.com',
            'https://login-user.kugou.com',
            'https://passport.kugou.com',
            'https://kugou.com',
          ],
          helperHint:
              '在酷狗官网点击登录，输入手机号验证码或账号密码完成验证后将自动同步账户。',
        ),
    };
  }
}

/// Pure Dart extractor that normalizes cookies and web storage gathered from
/// official login pages into formats accepted by platform API clients.
class WebLoginCredentialExtractor {
  WebLoginCredentialExtractor._();

  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36';

  /// Extracts a ready-to-pass cookie credential string for [platform], or
  /// returns `null` when required authentication fields are not yet present.
  static String? extractCredential(
    MusicPlatform platform,
    Map<String, String> cookies, {
    Map<String, String> storage = const {},
  }) {
    return switch (platform) {
      MusicPlatform.netease => extractNeteaseCookie(cookies, storage: storage),
      MusicPlatform.qq => extractQqCookie(cookies, storage: storage),
      MusicPlatform.kugou => extractKugouCookie(cookies, storage: storage),
    };
  }

  static String? _lookupCI(Map<String, String> map, List<String> names) {
    for (final want in names) {
      final lowerWant = want.toLowerCase();
      for (final entry in map.entries) {
        if (entry.key.toLowerCase() == lowerWant) {
          final v = entry.value.trim();
          if (v.isNotEmpty) return v;
        }
      }
    }
    return null;
  }

  static Map<String, String> parseQueryLikeKv(String raw) {
    final result = <String, String>{};
    var text = raw.trim();
    if (text.isEmpty) return result;
    if (text.contains('%26') || text.contains('%3D') || text.contains('%3d')) {
      try {
        text = Uri.decodeComponent(text);
      } catch (_) {}
    }
    for (final part in text.split(RegExp(r'[&;]'))) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final k = part.substring(0, idx).trim();
      var v = part.substring(idx + 1).trim();
      try {
        if (v.contains('%')) v = Uri.decodeComponent(v);
      } catch (_) {}
      if (k.isNotEmpty && v.isNotEmpty) {
        result[k] = v;
      }
    }
    return result;
  }

  static String? extractNeteaseCookie(
    Map<String, String> cookies, {
    Map<String, String> storage = const {},
  }) {
    final merged = <String, String>{...storage, ...cookies};
    final musicU = _lookupCI(merged, const ['MUSIC_U']);
    if (musicU == null || musicU.length < 10) return null;
    return 'MUSIC_U=$musicU';
  }

  static String? extractQqCookie(
    Map<String, String> cookies, {
    Map<String, String> storage = const {},
  }) {
    final merged = <String, String>{...storage, ...cookies};
    final key = _lookupCI(merged, const ['qqmusic_key', 'qm_keyst']);
    if (key == null || key.length < 8) return null;

    final rawUin = _lookupCI(
      merged,
      const ['uin', 'qqmusic_uin', 'wxuin', 'p_uin', 'musicid'],
    );
    if (rawUin == null) return null;
    final cleanUin = rawUin.replaceFirst(RegExp(r'^[oO]0*'), '');
    final uid = int.tryParse(cleanUin) ?? 0;
    if (uid <= 0) return null;

    final euin = _lookupCI(merged, const ['euin', 'encryptUin']);
    return euin != null && euin.isNotEmpty
        ? 'uin=$uid;qqmusic_key=$key;euin=$euin'
        : 'uin=$uid;qqmusic_key=$key';
  }

  static String? extractKugouCookie(
    Map<String, String> cookies, {
    Map<String, String> storage = const {},
  }) {
    final expanded = <String, String>{...storage, ...cookies};

    // Expand composite KuGoo cookie values such as "KugooID=12345&t=abcd..."
    // (including URL-encoded "KugooID%3D12345%26t%3D...").
    for (final compositeKey in const ['KuGoo', 'kugoo', 'kg_user']) {
      final raw = _lookupCI(expanded, [compositeKey]);
      if (raw != null &&
          (raw.contains('=') || raw.contains('%3D') || raw.contains('%3d'))) {
        for (final entry in parseQueryLikeKv(raw).entries) {
          expanded.putIfAbsent(entry.key, () => entry.value);
        }
      }
    }

    // Expand JSON payloads stored in localStorage/sessionStorage if present.
    for (final val in storage.values) {
      final t = val.trim();
      if (!t.startsWith('{')) continue;
      try {
        final decoded = jsonDecode(t);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final k = entry.key.toString();
            final v = entry.value?.toString().trim() ?? '';
            if (v.isNotEmpty) expanded.putIfAbsent(k, () => v);
          }
        }
      } catch (_) {}
    }

    final token = _lookupCI(expanded, const ['token', 't', 'kugou_token']);
    final rawUid =
        _lookupCI(expanded, const ['userid', 'uid', 'KugooID', 'kugooId']);
    if (token == null || token.length < 8 || rawUid == null) return null;
    final uid = int.tryParse(rawUid.trim()) ?? 0;
    if (uid <= 0) return null;

    return 'userid=$uid;token=$token';
  }
}

/// Manages shared Edge WebView2 environment on Windows and uniform cookie jar
/// access across Windows and Android.
class WebViewRuntimeManager {
  WebViewRuntimeManager._();

  static final WebViewRuntimeManager instance = WebViewRuntimeManager._();

  WebViewEnvironment? _windowsEnv;
  Future<WebViewEnvironment?>? _windowsEnvFuture;

  Future<WebViewEnvironment?> ensureWindowsEnvironment() async {
    if (kIsWeb || !Platform.isWindows) return null;
    if (_windowsEnv != null) return _windowsEnv;
    return _windowsEnvFuture ??= _createWindowsEnv();
  }

  Future<WebViewEnvironment?> _createWindowsEnv() async {
    try {
      final available = await WebViewEnvironment.getAvailableVersion();
      if (available == null) return null;
      final dataDir = await AppPaths.getDataDir();
      String? userDataFolder;
      if (dataDir != null) {
        final folder = Directory(AppPaths.join(dataDir.path, 'webview2_profile'));
        if (!await folder.exists()) {
          await folder.create(recursive: true);
        }
        userDataFolder = folder.path;
      }
      _windowsEnv = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: userDataFolder,
        ),
      );
      return _windowsEnv;
    } catch (_) {
      return null;
    }
  }

  Future<CookieManager> getCookieManager() async {
    if (!kIsWeb && Platform.isWindows) {
      final env = await ensureWindowsEnvironment();
      if (env != null) {
        return CookieManager.instance(webViewEnvironment: env);
      }
    }
    return CookieManager.instance();
  }

  Future<void> clearAllCookies() async {
    try {
      final cm = await getCookieManager();
      await cm.deleteAllCookies();
    } catch (_) {}
  }

  /// Collects HttpOnly + JS-accessible cookies and browser storage for
  /// [platform], returning a formatted login credential string if available.
  Future<String?> tryExtractCredential(
    MusicPlatform platform, {
    InAppWebViewController? controller,
    String? currentUrl,
  }) async {
    final cfg = WebLoginPlatformConfig.forPlatform(platform);
    final urlsToCheck = <String>{
      ...cfg.cookieCheckUrls,
      if (currentUrl != null && currentUrl.startsWith('http')) currentUrl,
    };

    final cookiesMap = <String, String>{};
    try {
      final cm = await getCookieManager();
      for (final rawUrl in urlsToCheck) {
        try {
          final list = await cm.getCookies(url: WebUri(rawUrl));
          for (final c in list) {
            final name = c.name.trim();
            final value = c.value?.toString().trim() ?? '';
            if (name.isNotEmpty && value.isNotEmpty) {
              cookiesMap[name] = value;
            }
          }
        } catch (_) {}
      }
    } catch (_) {}

    final storageMap = <String, String>{};
    if (controller != null) {
      try {
        final jsRes = await controller.evaluateJavascript(
          source: '''
(function() {
  try {
    var out = { cookie: document.cookie || '', ls: {}, ss: {} };
    if (window.localStorage) {
      for (var i = 0; i < localStorage.length; i++) {
        var k = localStorage.key(i);
        if (k) out.ls[k] = localStorage.getItem(k) || '';
      }
    }
    if (window.sessionStorage) {
      for (var j = 0; j < sessionStorage.length; j++) {
        var sk = sessionStorage.key(j);
        if (sk) out.ss[sk] = sessionStorage.getItem(sk) || '';
      }
    }
    return JSON.stringify(out);
  } catch (e) { return ''; }
})();
''',
        );
        final rawJson = jsRes?.toString().trim() ?? '';
        if (rawJson.startsWith('{')) {
          final decoded = jsonDecode(rawJson);
          if (decoded is Map) {
            final docCookie = decoded['cookie']?.toString() ?? '';
            if (docCookie.isNotEmpty) {
              for (final seg in docCookie.split(';')) {
                final idx = seg.indexOf('=');
                if (idx <= 0) continue;
                final k = seg.substring(0, idx).trim();
                final v = seg.substring(idx + 1).trim();
                if (k.isNotEmpty && v.isNotEmpty) {
                  cookiesMap.putIfAbsent(k, () => v);
                }
              }
            }
            for (final bagKey in const ['ls', 'ss']) {
              final bag = decoded[bagKey];
              if (bag is Map) {
                for (final e in bag.entries) {
                  final k = e.key.toString().trim();
                  final v = e.value?.toString().trim() ?? '';
                  if (k.isNotEmpty && v.isNotEmpty) {
                    storageMap[k] = v;
                  }
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    return WebLoginCredentialExtractor.extractCredential(
      platform,
      cookiesMap,
      storage: storageMap,
    );
  }
}
