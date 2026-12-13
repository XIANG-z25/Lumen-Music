import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppPaths {
  AppPaths._();

  static String join(String base, String child) {
    if (base.endsWith(Platform.pathSeparator)) {
      return '$base$child';
    }
    return '$base${Platform.pathSeparator}$child';
  }

  static Future<Directory?> getDataDir() async {
    if (Platform.isWindows) {
      final candidateDirs = <String>[
        join(File(Platform.resolvedExecutable).parent.path, 'data'),
        if (Platform.environment['LOCALAPPDATA']?.isNotEmpty == true)
          join(Platform.environment['LOCALAPPDATA']!, 'LumenMusic'),
      ];
      for (final dirPath in candidateDirs) {
        try {
          final dir = Directory(dirPath);
          if (!await dir.exists()) await dir.create(recursive: true);
          return dir;
        } catch (_) {}
      }
      return null;
    }

    try {
      final dir = await getApplicationSupportDirectory();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  static Future<Directory?> getAudioCacheDir() async {
    if (Platform.isWindows) {
      final candidateDirs = <String>[
        join(
          join(File(Platform.resolvedExecutable).parent.path, 'data'),
          'cache',
        ),
        if (Platform.environment['LOCALAPPDATA']?.isNotEmpty == true)
          join(
            join(Platform.environment['LOCALAPPDATA']!, 'LumenMusic'),
            'cache',
          ),
      ];
      for (final dirPath in candidateDirs) {
        try {
          final dir = Directory(dirPath);
          if (!await dir.exists()) await dir.create(recursive: true);
          return dir;
        } catch (_) {}
      }
      return null;
    }

    try {
      final tempDir = await getTemporaryDirectory();
      final cacheDir = Directory(join(tempDir.path, 'audio_cache'));
      if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
      return cacheDir;
    } catch (_) {
      return null;
    }
  }

  static Future<Directory?> getDownloadsDir() async {
    if (Platform.isWindows) {
      final dataDir = await getDataDir();
      if (dataDir == null) return null;
      final dlDir = Directory(join(dataDir.path, 'downloads'));
      if (!await dlDir.exists()) await dlDir.create(recursive: true);
      return dlDir;
    }

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final dlDir = Directory(join(docsDir.path, 'downloads'));
      if (!await dlDir.exists()) await dlDir.create(recursive: true);
      return dlDir;
    } catch (_) {
      return null;
    }
  }
}
