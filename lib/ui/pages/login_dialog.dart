import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api/netease_client.dart';
import '../../providers/auth_provider.dart';
import '../../theme/apple_music_theme.dart';

class LoginDialog extends ConsumerStatefulWidget {
  const LoginDialog({super.key});

  @override
  ConsumerState<LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends ConsumerState<LoginDialog> {
  int _tabIndex = 0;
  String? _unikey;
  String? _qrUrl;
  QrLoginState _qrState = QrLoginState.waitingScan;
  String _statusText = '请使用网易云音乐 App 扫码登录';
  bool _loadingQr = true;
  Timer? _pollTimer;

  final _cookieController = TextEditingController();
  bool _submittingCookie = false;
  String? _cookieError;

  @override
  void initState() {
    super.initState();
    _initQrLogin();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookieController.dispose();
    super.dispose();
  }

  Future<void> _initQrLogin() async {
    _pollTimer?.cancel();
    setState(() {
      _loadingQr = true;
      _qrState = QrLoginState.waitingScan;
      _statusText = '正在生成登录二维码...';
    });

    try {
      final key = await NeteaseClient.instance.getQrKey();
      if (!mounted) return;
      if (key.isEmpty) {
        setState(() {
          _loadingQr = false;
          _statusText = '获取二维码失败，请重试';
        });
        return;
      }
      setState(() {
        _unikey = key;
        _qrUrl = NeteaseClient.instance.getQrUrl(key);
        _loadingQr = false;
        _statusText = '请使用网易云音乐 App 扫码登录';
      });

      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
        if (!mounted || _unikey == null) return;
        try {
          final res = await NeteaseClient.instance.checkQrStatus(_unikey!);
          if (!mounted) return;
          setState(() => _qrState = res.state);
          switch (res.state) {
            case QrLoginState.waitingScan:
              setState(() => _statusText = '请使用网易云音乐 App 扫码登录');
            case QrLoginState.waitingConfirm:
              setState(() => _statusText = '已扫码，请在手机上点击确认登录');
            case QrLoginState.expired:
              _pollTimer?.cancel();
              setState(() => _statusText = '二维码已过期，请点击刷新');
            case QrLoginState.success:
              _pollTimer?.cancel();
              setState(() => _statusText = '登录成功，正在同步资料库...');
              await ref.read(authProvider.notifier).onQrLoginSuccess();
              if (mounted) Navigator.of(context).pop(true);
          }
        } catch (_) {}
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQr = false;
        _statusText = '网络错误: $e';
      });
    }
  }

  Future<void> _submitCookie() async {
    final value = _cookieController.text.trim();
    if (value.isEmpty) {
      setState(() => _cookieError = '请输入 MUSIC_U Cookie');
      return;
    }
    setState(() {
      _submittingCookie = true;
      _cookieError = null;
    });
    final ok = await ref.read(authProvider.notifier).loginWithCookie(value);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submittingCookie = false;
        _cookieError = ref.read(authProvider).error ?? '登录失败';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Dialog(
      backgroundColor: p.accent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    CupertinoIcons.music_note_2,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '登录网易云音乐账号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              CupertinoSlidingSegmentedControl<int>(
                groupValue: _tabIndex,
                backgroundColor: Colors.black.withValues(alpha: 0.22),
                thumbColor: Colors.white,
                children: {
                  0: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                    child: Text(
                      '扫码登录',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _tabIndex == 0 ? p.accent : Colors.white,
                      ),
                    ),
                  ),
                  1: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                    child: Text(
                      'Cookie 登录',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _tabIndex == 1 ? p.accent : Colors.white,
                      ),
                    ),
                  ),
                },
                onValueChanged: (val) {
                  if (val != null) setState(() => _tabIndex = val);
                },
              ),
              const SizedBox(height: 22),
              if (_tabIndex == 0) _buildQrTab(p) else _buildCookieTab(p),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQrTab(ThemePalette p) {
    return Column(
      children: [
        Container(
          width: 196,
          height: 196,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
          ),
          child: _loadingQr || _qrUrl == null
              ? const Center(child: CupertinoActivityIndicator())
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    QrImageView(
                      data: _qrUrl!,
                      version: QrVersions.auto,
                      size: 172,
                    ),
                    if (_qrState == QrLoginState.expired)
                      GestureDetector(
                        onTap: _initQrLogin,
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.78),
                          alignment: Alignment.center,
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.refresh, color: Colors.white),
                              SizedBox(height: 6),
                              Text(
                                '点击刷新',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        Text(
          _statusText,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _initQrLogin,
          icon: const Icon(CupertinoIcons.refresh, size: 15),
          label: const Text('刷新二维码', style: TextStyle(fontSize: 13)),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _buildCookieTab(ThemePalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '从浏览器 music.163.com 请求头中复制 MUSIC_U 值粘贴到下方：',
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _cookieController,
          maxLines: 3,
          style: const TextStyle(
            fontSize: 13,
            color: Colors.white,
          ),
          decoration: InputDecoration(
            hintText: '粘贴 MUSIC_U=... 或纯值',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.65)),
            filled: true,
            fillColor: Colors.black.withValues(alpha: 0.24),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.3)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.3)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white),
            ),
          ),
        ),
        if (_cookieError != null) ...[
          const SizedBox(height: 8),
          Text(
            _cookieError!,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _submittingCookie ? null : _submitCookie,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: p.accent,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: _submittingCookie
              ? CupertinoActivityIndicator(color: p.accent)
              : const Text(
                  '使用 Cookie 登录',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
        ),
      ],
    );
  }
}
