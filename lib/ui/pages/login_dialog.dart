import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/api/kugou_client.dart';
import '../../core/api/netease_client.dart';
import '../../core/api/qq_music_client.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../widgets/platform_badge.dart';
import 'webview_login_dialog.dart';

class LoginDialog extends ConsumerStatefulWidget {
  final MusicPlatform initialPlatform;

  const LoginDialog({
    super.key,
    this.initialPlatform = MusicPlatform.netease,
  });

  @override
  ConsumerState<LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends ConsumerState<LoginDialog> {
  late MusicPlatform _platform;
  int _tabIndex = 0; // 0 = QR, 1 = Cookie
  bool _qqUseWechatQr = false;

  String? _qrKey;
  String? _qrUrl;
  List<int>? _qrImageBytes;
  QrLoginState _qrState = QrLoginState.waitingScan;
  String _statusText = '正在生成登录二维码...';
  bool _loadingQr = true;
  Timer? _pollTimer;
  int _qrSessionSeq = 0;

  final _cookieController = TextEditingController();
  bool _submittingCookie = false;
  String? _cookieError;

  @override
  void initState() {
    super.initState();
    _platform = widget.initialPlatform;
    _initQrLogin();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookieController.dispose();
    super.dispose();
  }

  void _switchPlatform(MusicPlatform target) {
    if (_platform == target) return;
    _pollTimer?.cancel();
    setState(() {
      _platform = target;
      _cookieError = null;
      _cookieController.clear();
    });
    if (_tabIndex == 0) {
      _initQrLogin();
    }
  }

  Future<void> _initQrLogin() async {
    _pollTimer?.cancel();
    final seq = ++_qrSessionSeq;
    setState(() {
      _loadingQr = true;
      _qrKey = null;
      _qrUrl = null;
      _qrImageBytes = null;
      _qrState = QrLoginState.waitingScan;
      _statusText = '正在生成${_platform.label}二维码...';
    });

    try {
      switch (_platform) {
        case MusicPlatform.netease:
          final key = await NeteaseClient.instance.getQrKey();
          if (!mounted || seq != _qrSessionSeq) return;
          if (key.isEmpty) {
            setState(() {
              _loadingQr = false;
              _statusText = '获取二维码失败，请重试';
            });
            return;
          }
          setState(() {
            _qrKey = key;
            _qrUrl = NeteaseClient.instance.getQrUrl(key);
            _loadingQr = false;
            _statusText = '请使用网易云音乐 App 扫码登录';
          });
          _startPollLoop(seq);

        case MusicPlatform.qq:
          final session = _qqUseWechatQr
              ? await QQMusicClient.instance.createWechatQrLogin()
              : await QQMusicClient.instance.createQqQrLogin();
          if (!mounted || seq != _qrSessionSeq) return;
          setState(() {
            _qrKey = session.key;
            _qrImageBytes = session.imageBytes;
            _loadingQr = false;
            _statusText = _qqUseWechatQr
                ? '请使用微信扫码登录 QQ 音乐'
                : '请使用手机 QQ 扫码登录 QQ 音乐';
          });
          _startPollLoop(seq);

        case MusicPlatform.kugou:
          final session = await KugouClient.instance.createQrLogin();
          if (!mounted || seq != _qrSessionSeq) return;
          setState(() {
            _qrKey = session.key;
            _qrUrl = session.qrUrl;
            _loadingQr = false;
            _statusText = '请使用酷狗音乐 App 扫码登录';
          });
          _startPollLoop(seq);
      }
    } catch (e) {
      if (!mounted || seq != _qrSessionSeq) return;
      setState(() {
        _loadingQr = false;
        _statusText = '获取二维码失败: $e';
      });
    }
  }

  void _startPollLoop(int seq) {
    _pollTimer?.cancel();
    var pollingNow = false;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted || seq != _qrSessionSeq || _qrKey == null || pollingNow) {
        return;
      }
      pollingNow = true;
      try {
        final res = switch (_platform) {
          MusicPlatform.netease =>
            await NeteaseClient.instance.checkQrStatus(_qrKey!),
          MusicPlatform.qq => _qqUseWechatQr
              ? await QQMusicClient.instance.pollWechatQrLogin(_qrKey!)
              : await QQMusicClient.instance.pollQqQrLogin(_qrKey!),
          MusicPlatform.kugou =>
            await KugouClient.instance.pollQrLogin(_qrKey!),
        };
        if (!mounted || seq != _qrSessionSeq) return;
        setState(() {
          _qrState = res.state;
          _statusText = res.message.isNotEmpty ? res.message : _statusText;
        });
        if (res.state == QrLoginState.expired) {
          _pollTimer?.cancel();
        } else if (res.state == QrLoginState.success) {
          _pollTimer?.cancel();
          setState(() => _statusText = '登录成功，正在同步${_platform.shortLabel}资料库...');
          await ref.read(authProvider.notifier).onQrLoginSuccess(_platform);
          if (mounted) Navigator.of(context).pop(true);
        }
      } catch (e) {
        if (mounted && seq == _qrSessionSeq) {
          setState(() => _statusText = '轮询异常: $e');
        }
      } finally {
        pollingNow = false;
      }
    });
  }

  Future<void> _openWebLogin() async {
    _pollTimer?.cancel();
    final ok = await showWebViewLoginDialog(context, platform: _platform);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else if (_tabIndex == 0 && _qrKey == null) {
      unawaited(_initQrLogin());
    } else if (_tabIndex == 0 && _qrKey != null) {
      _startPollLoop(++_qrSessionSeq);
    }
  }

  Future<void> _submitCookie() async {
    final value = _cookieController.text.trim();
    if (value.isEmpty) {
      setState(() => _cookieError = '请先粘贴 Cookie 内容');
      return;
    }
    setState(() {
      _submittingCookie = true;
      _cookieError = null;
    });
    final ok = await ref
        .read(authProvider.notifier)
        .loginWithCookie(value, platform: _platform);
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
    final platformAccent = Color(_platform.colorValue);
    return Dialog(
      backgroundColor: platformAccent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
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
                  Expanded(
                    child: Text(
                      '登录${_platform.label}账号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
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
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final plat in MusicPlatform.values) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _switchPlatform(plat),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _platform == plat
                                ? Colors.white
                                : Colors.black.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              PlatformBadge(platform: plat, compact: true),
                              const SizedBox(width: 5),
                              Text(
                                plat.shortLabel,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: _platform == plat
                                      ? platformAccent
                                      : Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (plat != MusicPlatform.values.last)
                      const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              CupertinoSlidingSegmentedControl<int>(
                groupValue: _tabIndex,
                backgroundColor: Colors.black.withValues(alpha: 0.22),
                thumbColor: Colors.white,
                children: {
                  0: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '扫码登录',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _tabIndex == 0 ? platformAccent : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  1: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '网页/手机',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _tabIndex == 1 ? platformAccent : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  2: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Cookie 登录',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _tabIndex == 2 ? platformAccent : Colors.white,
                        ),
                      ),
                    ),
                  ),
                },
                onValueChanged: (val) {
                  if (val == null) return;
                  setState(() => _tabIndex = val);
                  if (val == 0 && _qrKey == null) {
                    _initQrLogin();
                  }
                },
              ),
              const SizedBox(height: 18),
              if (_tabIndex == 0)
                _buildQrTab(platformAccent)
              else if (_tabIndex == 1)
                _buildWebLoginTab(platformAccent)
              else
                _buildCookieTab(platformAccent),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQrTab(Color accent) {
    Widget qrContent;
    if (_loadingQr) {
      qrContent = const Center(child: CupertinoActivityIndicator());
    } else if (_qrImageBytes != null) {
      qrContent = Image.memory(
        Uint8List.fromList(_qrImageBytes!),
        width: 172,
        height: 172,
        fit: BoxFit.contain,
      );
    } else if (_qrUrl != null) {
      qrContent = QrImageView(
        data: _qrUrl!,
        version: QrVersions.auto,
        size: 172,
      );
    } else {
      qrContent = Center(
        child: Icon(
          CupertinoIcons.exclamationmark_triangle,
          color: accent,
          size: 28,
        ),
      );
    }

    return Column(
      children: [
        if (_platform == MusicPlatform.qq) ...[
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _qqUseWechatQr,
            backgroundColor: Colors.black.withValues(alpha: 0.2),
            thumbColor: Colors.white,
            children: {
              false: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                child: Text(
                  '手机 QQ 扫码',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: !_qqUseWechatQr ? accent : Colors.white,
                  ),
                ),
              ),
              true: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                child: Text(
                  '微信扫码',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _qqUseWechatQr ? accent : Colors.white,
                  ),
                ),
              ),
            },
            onValueChanged: (useWechat) {
              if (useWechat == null || useWechat == _qqUseWechatQr) return;
              setState(() => _qqUseWechatQr = useWechat);
              _initQrLogin();
            },
          ),
          const SizedBox(height: 12),
        ],
        Container(
          width: 196,
          height: 196,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              qrContent,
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
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _statusText,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _initQrLogin,
          icon: const Icon(CupertinoIcons.refresh, size: 15),
          label: const Text('刷新二维码', style: TextStyle(fontSize: 13)),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
        ),
        TextButton(
          onPressed: () => setState(() => _tabIndex = 1),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white.withValues(alpha: 0.92),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.device_phone_portrait, size: 15),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  '单机不便扫码？点此用手机号 / 网页登录',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWebLoginTab(Color accent) {
    final description = switch (_platform) {
      MusicPlatform.netease =>
        '通过内置安全浏览器打开网易云官网，可使用手机号 + 短信验证码或账号密码登录并直接通过云盾滑块验证。登录完成后自动读取凭证。',
      MusicPlatform.qq =>
        '通过内置安全浏览器打开 QQ 音乐官网，支持 QQ 快捷授权、微信、手机号及安全滑块验证，登录完成后自动同步账号。',
      MusicPlatform.kugou =>
        '通过内置安全浏览器打开酷狗官网，可使用手机号 + 短信验证码或账号密码登录，登录完成后自动导入登录态。',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    CupertinoIcons.globe,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_platform.label}官方网页登录',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                description,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _openWebLogin,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(CupertinoIcons.arrow_up_right_square, size: 17),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '打开 ${_platform.shortLabel} 官方登录页（支持手机号/验证码）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCookieTab(Color accent) {
    final instructions = switch (_platform) {
      MusicPlatform.netease =>
        '从浏览器 music.163.com 请求头中复制 MUSIC_U 值粘贴到下方：',
      MusicPlatform.qq =>
        '从 y.qq.com 复制 Cookie 粘贴到下方（需包含 uin 与 qqmusic_key 或 qm_keyst，可含 euin）：',
      MusicPlatform.kugou =>
        '粘贴酷狗登录凭证（格式：userid=123456;token=xxx）：',
    };
    final hint = switch (_platform) {
      MusicPlatform.netease => '粘贴 MUSIC_U=... 或纯值',
      MusicPlatform.qq => 'uin=...; qqmusic_key=...; euin=...',
      MusicPlatform.kugou => 'userid=...; token=...',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          instructions,
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _cookieController,
          maxLines: 3,
          style: const TextStyle(fontSize: 13, color: Colors.white),
          decoration: InputDecoration(
            hintText: hint,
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
            foregroundColor: accent,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: _submittingCookie
              ? CupertinoActivityIndicator(color: accent)
              : Text(
                  '登录${_platform.shortLabel}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ],
    );
  }
}
