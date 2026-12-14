import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppPaths {
  AppPaths._();

  static const int defaultAudioCacheLimitBytes = 2 * 1024 * 1024 * 1024;

  static Future<void> touchCacheFile(File file) async {
    try {
      if (await file.exists()) {
        await file.setLastModified(DateTime.now());
      }
    } catch (_) {}
  }

  /// Evicts least-recently-used cached audio files so total size does not exceed
  /// [maxBytes] (500 MB default). Keeps [excludePath] untouched.
  static Future<int> pruneAudioCacheLru({
    Directory? dirOverride,
    int maxBytes = defaultAudioCacheLimitBytes,
    String? excludePath,
  }) async {
    final dir = dirOverride ?? await getAudioCacheDir();
    if (dir == null || !await dir.exists()) return 0;

    final entries = <({File file, int size, DateTime modified})>[];
    var totalBytes = 0;
    final now = DateTime.now();

    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          if (entity.path.endsWith('.part')) {
            if (now.difference(stat.modified).inMinutes >= 30) {
              await entity.delete();
            }
            continue;
          }
          totalBytes += stat.size;
          entries.add((file: entity, size: stat.size, modified: stat.modified));
        } catch (_) {}
      }
    } catch (_) {
      return 0;
    }

    if (maxBytes <= 0 || totalBytes <= maxBytes) return 0;

    entries.sort((a, b) => a.modified.compareTo(b.modified));
    var deleted = 0;
    for (final entry in entries) {
      if (totalBytes <= maxBytes) break;
      if (excludePath != null && entry.file.path == excludePath) continue;
      try {
        await entry.file.delete();
        totalBytes -= entry.size;
        deleted++;
      } catch (_) {}
    }
    return deleted;
  }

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
