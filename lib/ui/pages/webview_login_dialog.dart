import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/web_login_helper.dart';
import '../../core/system/android_system_service.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/platform_badge.dart';

Future<bool> showWebViewLoginDialog(
  BuildContext context, {
  required MusicPlatform platform,
}) async {
  final isMobile = Platform.isAndroid || Platform.isIOS || isMobileUi(context);
  if (isMobile) {
    final res = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WebViewLoginPage(platform: platform, fullScreen: true),
      ),
    );
    return res == true;
  }

  final res = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 720),
        child: WebViewLoginPage(platform: platform, fullScreen: false),
      ),
    ),
  );
  return res == true;
}

class WebViewLoginPage extends ConsumerStatefulWidget {
  final MusicPlatform platform;
  final bool fullScreen;

  const WebViewLoginPage({
    super.key,
    required this.platform,
    this.fullScreen = true,
  });

  @override
  ConsumerState<WebViewLoginPage> createState() => _WebViewLoginPageState();
}

class _WebViewLoginPageState extends ConsumerState<WebViewLoginPage> {
  InAppWebViewController? _controller;
  WebViewEnvironment? _windowsEnv;
  bool _preparingEnv = true;
  bool _envUnavailable = false;
  late bool _mobileMode;

  double _loadProgress = 0;
  String _currentUrl = '';
  String? _statusBanner;
  bool _scanning = false;
  bool _verifying = false;
  bool _completed = false;
  Timer? _pollTimer;
  final Set<String> _rejectedCredentials = {};

  WebLoginPlatformConfig get _config =>
      WebLoginPlatformConfig.forPlatform(widget.platform);

  @override
  void initState() {
    super.initState();
    _mobileMode = Platform.isAndroid || Platform.isIOS;
    _currentUrl = _config.initialUrl(mobileMode: _mobileMode);
    _initEnvironment();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initEnvironment() async {
    if (Platform.isWindows) {
      final env =
          await WebViewRuntimeManager.instance.ensureWindowsEnvironment();
      if (!mounted) return;
      if (env == null) {
        setState(() {
          _preparingEnv = false;
          _envUnavailable = true;
        });
        return;
      }
      _windowsEnv = env;
    }
    if (!mounted) return;
    setState(() {
      _preparingEnv = false;
    });
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (!mounted || _completed || _verifying) return;
      unawaited(_scanAndTryLogin(manual: false));
    });
  }

  Future<void> _scanAndTryLogin({required bool manual}) async {
    if (!mounted || _completed || _verifying || _scanning) return;
    _scanning = true;
    try {
      final credential =
          await WebViewRuntimeManager.instance.tryExtractCredential(
        widget.platform,
        controller: _controller,
        currentUrl: _currentUrl,
      );
      if (!mounted || _completed) return;

      if (credential == null || credential.isEmpty) {
        if (manual) {
          setState(() {
            _statusBanner =
                '暂未检测到 ${widget.platform.shortLabel} 完整登录凭证，请先在网页完成登录验证';
          });
        }
        return;
      }

      if (!manual && _rejectedCredentials.contains(credential)) {
        return;
      }

      setState(() {
        _verifying = true;
        _statusBanner = '检测到登录凭证，正在校验并同步${widget.platform.shortLabel}账号...';
      });

      final ok = await ref
          .read(authProvider.notifier)
          .loginWithCookie(credential, platform: widget.platform);
      if (!mounted) return;

      if (ok) {
        _completed = true;
        _pollTimer?.cancel();
        Navigator.of(context).pop(true);
      } else {
        _rejectedCredentials.add(credential);
        setState(() {
          _verifying = false;
          _statusBanner = '检测到旧凭证已失效，请在网页中重新登录（或点右上角清除登录态）';
        });
      }
    } finally {
      _scanning = false;
    }
  }

  Future<void> _toggleDesktopMobileMode() async {
    final nextMobile = !_mobileMode;
    setState(() {
      _mobileMode = nextMobile;
      _statusBanner =
          nextMobile ? '已切换为手机版登录页面' : '已切换为桌面版登录页面';
    });
    final ctrl = _controller;
    if (ctrl == null) return;
    await ctrl.setSettings(
      settings: _buildWebSettings(mobileMode: nextMobile),
    );
    await ctrl.loadUrl(
      urlRequest: URLRequest(
        url: WebUri(_config.initialUrl(mobileMode: nextMobile)),
      ),
    );
  }

  Future<void> _clearSessionAndReload() async {
    _rejectedCredentials.clear();
    setState(() {
      _statusBanner = '正在清空网页缓存与登录态...';
    });
    await WebViewRuntimeManager.instance.clearAllCookies();
    final ctrl = _controller;
    if (ctrl != null) {
      await ctrl.evaluateJavascript(
        source:
            'try { localStorage.clear(); sessionStorage.clear(); } catch (_) {}',
      );
      await ctrl.loadUrl(
        urlRequest: URLRequest(
          url: WebUri(_config.initialUrl(mobileMode: _mobileMode)),
        ),
      );
    }
    if (mounted) {
      setState(() {
        _statusBanner = '已清空网页登录态，请重新使用手机号或账号登录';
      });
    }
  }

  InAppWebViewSettings _buildWebSettings({required bool mobileMode}) {
    return InAppWebViewSettings(
      javaScriptEnabled: true,
      domStorageEnabled: true,
      databaseEnabled: true,
      thirdPartyCookiesEnabled: true,
      useShouldOverrideUrlLoading: true,
      javaScriptCanOpenWindowsAutomatically: true,
      supportMultipleWindows: true,
      useWideViewPort: !mobileMode,
      loadWithOverviewMode: !mobileMode,
      userAgent: mobileMode
          ? WebLoginCredentialExtractor.mobileUserAgent
          : WebLoginCredentialExtractor.desktopUserAgent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final platformAccent = Color(widget.platform.colorValue);

    return Scaffold(
      backgroundColor: p.windowBg,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(false),
          icon: Icon(CupertinoIcons.xmark, color: p.textPrimary, size: 19),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            PlatformBadge(platform: widget.platform, compact: true, solid: true),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _config.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '后退一页',
            onPressed: () async {
              final ctrl = _controller;
              if (ctrl != null && await ctrl.canGoBack()) {
                await ctrl.goBack();
              }
            },
            icon: Icon(CupertinoIcons.chevron_left, size: 18, color: p.textPrimary),
          ),
          IconButton(
            tooltip: '刷新网页',
            onPressed: () => _controller?.reload(),
            icon: Icon(CupertinoIcons.refresh, size: 17, color: p.textPrimary),
          ),
          IconButton(
            tooltip: _mobileMode ? '切换桌面版页面' : '切换手机版页面',
            onPressed: _toggleDesktopMobileMode,
            icon: Icon(
              _mobileMode
                  ? CupertinoIcons.desktopcomputer
                  : CupertinoIcons.device_phone_portrait,
              size: 18,
              color: p.textPrimary,
            ),
          ),
          IconButton(
            tooltip: '清空网页 Cookie 并重试',
            onPressed: _clearSessionAndReload,
            icon: Icon(CupertinoIcons.trash, size: 17, color: p.textSecondary),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10, left: 2),
            child: FilledButton(
              onPressed:
                  _verifying ? null : () => _scanAndTryLogin(manual: true),
              style: FilledButton.styleFrom(
                backgroundColor: platformAccent,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              child: _verifying
                  ? const CupertinoActivityIndicator(color: Colors.white)
                  : const Text(
                      '完成提取',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: p.surfaceElevated,
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.info_circle,
                  size: 14,
                  color: platformAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _statusBanner ?? _config.helperHint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          if (_loadProgress > 0 && _loadProgress < 1.0)
            LinearProgressIndicator(
              value: _loadProgress,
              minHeight: 2,
              backgroundColor: p.divider,
              color: platformAccent,
            ),
          Expanded(
            child: _buildWebViewBody(p, platformAccent),
          ),
        ],
      ),
    );
  }

  Widget _buildWebViewBody(ThemePalette p, Color platformAccent) {
    if (_preparingEnv) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(),
            SizedBox(height: 10),
            Text('正在初始化安全网页环境...'),
          ],
        ),
      );
    }

    if (_envUnavailable) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.exclamationmark_triangle,
                size: 36,
                color: platformAccent,
              ),
              const SizedBox(height: 12),
              Text(
                '当前系统未检测到 Microsoft Edge WebView2 运行时',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '请安装系统 WebView2 Runtime 后重试，或返回使用扫码 / 手动 Cookie 登录。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: p.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return InAppWebView(
      webViewEnvironment: _windowsEnv,
      initialUrlRequest: URLRequest(
        url: WebUri(_config.initialUrl(mobileMode: _mobileMode)),
      ),
      initialSettings: _buildWebSettings(mobileMode: _mobileMode),
      onWebViewCreated: (controller) {
        _controller = controller;
      },
      onProgressChanged: (_, progress) {
        if (mounted) {
          setState(() => _loadProgress = progress / 100.0);
        }
      },
      onLoadStop: (_, url) {
        _currentUrl = url?.toString() ?? _currentUrl;
        unawaited(_scanAndTryLogin(manual: false));
      },
      onUpdateVisitedHistory: (_, url, __) {
        _currentUrl = url?.toString() ?? _currentUrl;
        unawaited(_scanAndTryLogin(manual: false));
      },
      onCreateWindow: (controller, createWindowAction) async {
        final req = createWindowAction.request;
        final uri = req.url;
        if (uri != null &&
            (uri.scheme == 'http' || uri.scheme == 'https')) {
          await controller.loadUrl(urlRequest: req);
        }
        return false;
      },
      shouldOverrideUrlLoading: (_, navigationAction) async {
        final uri = navigationAction.request.url;
        if (uri == null) return NavigationActionPolicy.ALLOW;
        final scheme = uri.scheme.toLowerCase();
        if (scheme == 'http' ||
            scheme == 'https' ||
            scheme == 'about' ||
            scheme == 'data' ||
            scheme == 'blob') {
          return NavigationActionPolicy.ALLOW;
        }
        if (Platform.isAndroid &&
            (scheme == 'mqqapi' ||
                scheme == 'wtloginmqq' ||
                scheme == 'mqq' ||
                scheme == 'weixin')) {
          unawaited(AndroidSystemService.openUrl(uri.toString()));
        }
        return NavigationActionPolicy.CANCEL;
      },
    );
  }
}
