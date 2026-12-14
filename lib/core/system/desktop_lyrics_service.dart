import 'dart:io';

import 'package:flutter/services.dart';

import '../../models/settings_models.dart';

/// Cross-platform native bridge for floating Desktop Lyrics on Windows
/// (`UpdateLayeredWindow` + GDI+) and Android (`TYPE_APPLICATION_OVERLAY`).
class DesktopLyricsService {
  DesktopLyricsService._();

  static final DesktopLyricsService instance = DesktopLyricsService._();

  static const MethodChannel _channel =
      MethodChannel('com.lumenmusic/desktop_lyrics');

  void Function(String action, Map<String, dynamic> data)? _onEvent;
  bool _initialized = false;

  void init({
    required void Function(String action, Map<String, dynamic> data) onEvent,
  }) {
    _onEvent = onEvent;
    if (!(Platform.isWindows || Platform.isAndroid) || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDesktopLyricsAction') {
        final args = call.arguments;
        if (args is Map) {
          final map = Map<String, dynamic>.from(args);
          final action = map['action']?.toString() ?? '';
          if (action.isNotEmpty) {
            _onEvent?.call(action, map);
          }
        }
      }
      return null;
    });
  }

  void dispose() {
    _onEvent = null;
    if (!(Platform.isWindows || Platform.isAndroid) || !_initialized) return;
    _initialized = false;
    _channel.setMethodCallHandler(null);
  }

  Future<bool> hasOverlayPermission() async {
    if (Platform.isWindows) return true;
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('hasOverlayPermission');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestOverlayPermission() async {
    if (Platform.isWindows) return true;
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('requestOverlayPermission');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setVisible(bool visible) async {
    if (!(Platform.isWindows || Platform.isAndroid)) return;
    try {
      await _channel.invokeMethod<bool>('setVisible', {'visible': visible});
    } catch (_) {}
  }

  Future<void> applyConfig(DesktopLyricsConfig config) async {
    if (!(Platform.isWindows || Platform.isAndroid)) return;
    try {
      await _channel.invokeMethod<bool>('updateConfig', config.toJson());
    } catch (_) {}
  }

  Future<void> updateLyricState({
    required String mainLine,
    required String subLine,
    required String songTitle,
    required String artist,
    required bool isPlaying,
    required double lineProgress,
    required int songId,
  }) async {
    if (!(Platform.isWindows || Platform.isAndroid)) return;
    try {
      await _channel.invokeMethod<bool>('updateLyricState', {
        'mainLine': mainLine,
        'subLine': subLine,
        'songTitle': songTitle,
        'artist': artist,
        'isPlaying': isPlaying,
        'lineProgress': lineProgress.clamp(0.0, 1.0),
        'songId': songId,
      });
    } catch (_) {}
  }

  Future<void> destroy() async {
    if (!(Platform.isWindows || Platform.isAndroid)) return;
    try {
      await _channel.invokeMethod<bool>('destroy');
    } catch (_) {}
  }
}
