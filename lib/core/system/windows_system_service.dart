import 'dart:io';

import 'package:flutter/services.dart';

class WindowsSystemService {
  WindowsSystemService._();

  static const MethodChannel _channel =
      MethodChannel('com.lumenmusic/system');

  static Future<String?> pickFolder({String title = '选择本地音乐文件夹'}) async {
    if (!Platform.isWindows) return null;
    try {
      final path = await _channel.invokeMethod<String>('pickFolder', {
        'title': title,
      });
      if (path == null || path.trim().isEmpty) return null;
      return path.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> revealFile(String filePath) async {
    if (!Platform.isWindows || filePath.trim().isEmpty) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('revealFile', {
        'path': filePath,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openUrl(String url) async {
    if (!Platform.isWindows || url.trim().isEmpty) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {
        'url': url.trim(),
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
