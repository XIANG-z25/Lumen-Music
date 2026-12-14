import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Flutter desktop UI with the native Win32 system tray implemented
/// inside `FlutterWindow` (`windows/runner/windows_tray.*`).
class WindowsTrayService {
  WindowsTrayService._();

  static final WindowsTrayService instance = WindowsTrayService._();

  static const MethodChannel _channel = MethodChannel('com.lumenmusic/tray');

  void Function(String action)? _onAction;
  bool _initialized = false;

  void init({required void Function(String action) onAction}) {
    _onAction = onAction;
    if (!Platform.isWindows || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onTrayAction') {
        final action = call.arguments?.toString();
        if (action != null && action.isNotEmpty) {
          _onAction?.call(action);
        }
      }
      return null;
    });
  }

  void dispose() {
    _onAction = null;
    if (!Platform.isWindows || !_initialized) return;
    _initialized = false;
    _channel.setMethodCallHandler(null);
  }

  Future<void> setCloseBehavior(bool minimizeToTray) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<bool>('setCloseBehavior', {
        'minimizeToTray': minimizeToTray,
      });
    } catch (_) {}
  }

  Future<bool> updateState({
    required String tooltip,
    String songTitle = '',
    required bool isPlaying,
    bool desktopLyricsVisible = false,
    bool desktopLyricsLocked = false,
  }) async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('updateState', {
        'tooltip': tooltip,
        'songTitle': songTitle,
        'isPlaying': isPlaying,
        'desktopLyricsVisible': desktopLyricsVisible,
        'desktopLyricsLocked': desktopLyricsLocked,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> hideToTray({bool showBalloon = false}) async {
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('hideToTray', {
        'showBalloon': showBalloon,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> showMainWindow() async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<bool>('showMainWindow');
    } catch (_) {}
  }

  Future<void> exitApp() async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<bool>('exitApp');
    } catch (_) {}
  }
}
