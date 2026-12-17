import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'app_paths.dart';

/// Small on-disk cache for cover art.
///
/// Covers used to be downloaded again after every app start, which kept the
/// radio awake and made the first scroll through a list stutter. Entries live in
/// the system cache directory, so Android may reclaim them at any time.
class ArtworkDiskCache {
  ArtworkDiskCache._();

  static final ArtworkDiskCache instance = ArtworkDiskCache._();

  static const int maxBytes = 150 * 1024 * 1024;

  /// Deferred so pruning never competes with app start-up.
  static const Duration _pruneDelay = Duration(seconds: 45);

  Future<Directory?>? _dir;
  Timer? _pruneTimer;

  Future<Directory?> _resolveDir() => _dir ??= _openDir();

  Future<Directory?> _openDir() async {
    // Only mobile needs this; desktop builds are portable and keep no temp data.
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory(AppPaths.join(temp.path, 'artwork_cache'));
      await dir.create(recursive: true);
      _pruneTimer ??= Timer(_pruneDelay, () {
        unawaited(
          AppPaths.pruneAudioCacheLru(dirOverride: dir, maxBytes: maxBytes),
        );
      });
      return dir;
    } catch (_) {
      return null;
    }
  }

  static String _fileName(String url) => sha1.convert(utf8.encode(url)).toString();

  Future<Uint8List?> read(String url) async {
    final dir = await _resolveDir();
    if (dir == null) return null;
    try {
      final bytes =
          await File(AppPaths.join(dir.path, _fileName(url))).readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String url, Uint8List bytes) async {
    if (bytes.isEmpty) return;
    final dir = await _resolveDir();
    if (dir == null) return;
    final path = AppPaths.join(dir.path, _fileName(url));
    try {
      // Write then rename, so a killed process never leaves half a file behind.
      final part = File('$path.part');
      await part.writeAsBytes(bytes);
      await part.rename(path);
    } catch (_) {}
  }

  /// Path of the cached file for [url], downloading it with [fetch] if needed.
  Future<String?> ensureFile(
    String url,
    Future<Uint8List> Function() fetch,
  ) async {
    final dir = await _resolveDir();
    if (dir == null || url.isEmpty) return null;
    final file = File(AppPaths.join(dir.path, _fileName(url)));
    try {
      if (!await file.exists()) await write(url, await fetch());
      return await file.exists() ? file.path : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> remove(String url) async {
    final dir = await _resolveDir();
    if (dir == null) return;
    try {
      await File(AppPaths.join(dir.path, _fileName(url))).delete();
    } catch (_) {}
  }
}
