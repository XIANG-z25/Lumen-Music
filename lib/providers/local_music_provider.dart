import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/music_platform_service.dart';
import '../core/audio/local_tag_parser.dart';
import '../core/system/android_system_service.dart';
import '../core/system/app_paths.dart';
import '../core/system/windows_system_service.dart';
import '../models/music_models.dart';
import 'player_provider.dart';

class DownloadedTrack {
  final SongItem song;
  final String filePath;
  final String qualityLabel;
  final int fileSizeBytes;
  final DateTime downloadedAt;

  const DownloadedTrack({
    required this.song,
    required this.filePath,
    required this.qualityLabel,
    required this.fileSizeBytes,
    required this.downloadedAt,
  });

  Map<String, dynamic> toJson() => {
        'song': song.toJson(),
        'filePath': filePath,
        'qualityLabel': qualityLabel,
        'fileSizeBytes': fileSizeBytes,
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  factory DownloadedTrack.fromJson(Map<String, dynamic> json) {
    final songMap = json['song'] as Map<String, dynamic>? ?? const {};
    final filePath = json['filePath']?.toString() ?? '';
    final baseSong = SongItem.fromJson(songMap);
    final withPath = SongItem(
      id: baseSong.id,
      name: baseSong.name,
      artists: baseSong.artists,
      album: baseSong.album,
      duration: baseSong.duration,
      fee: baseSong.fee,
      localPath: filePath.isNotEmpty ? filePath : baseSong.localPath,
    );
    return DownloadedTrack(
      song: withPath,
      filePath: filePath,
      qualityLabel: json['qualityLabel']?.toString() ?? '',
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      downloadedAt: DateTime.tryParse(json['downloadedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class LocalMusicState {
  final List<String> scannedFolders;
  final List<SongItem> scannedTracks;
  final List<DownloadedTrack> downloadedTracks;
  final Map<int, double> activeDownloads;
  final String downloadDirectory;
  final bool isScanning;

  const LocalMusicState({
    this.scannedFolders = const [],
    this.scannedTracks = const [],
    this.downloadedTracks = const [],
    this.activeDownloads = const {},
    this.downloadDirectory = '',
    this.isScanning = false,
  });

  static final Expando<Set<String>> _downloadedKeysCache = Expando();

  /// Keys of all downloaded songs. Cached per list instance, so the same set is
  /// returned until a download is added or removed and lookups stay O(1).
  Set<String> get downloadedKeys =>
      _downloadedKeysCache[downloadedTracks] ??= {
        for (final d in downloadedTracks) d.song.uniqueKey,
      };

  bool isDownloaded(int songId, {String? uniqueKey}) {
    if (uniqueKey != null && uniqueKey.isNotEmpty) {
      return downloadedKeys.contains(uniqueKey);
    }
    return downloadedTracks.any((d) => d.song.id == songId);
  }

  bool isSongDownloaded(SongItem song) =>
      downloadedKeys.contains(song.uniqueKey);

  List<SongItem> get allPlayableLocalSongs => [
        ...downloadedTracks.map((d) => d.song),
        ...scannedTracks,
      ];

  LocalMusicState copyWith({
    List<String>? scannedFolders,
    List<SongItem>? scannedTracks,
    List<DownloadedTrack>? downloadedTracks,
    Map<int, double>? activeDownloads,
    String? downloadDirectory,
    bool? isScanning,
  }) {
    return LocalMusicState(
      scannedFolders: scannedFolders ?? this.scannedFolders,
      scannedTracks: scannedTracks ?? this.scannedTracks,
      downloadedTracks: downloadedTracks ?? this.downloadedTracks,
      activeDownloads: activeDownloads ?? this.activeDownloads,
      downloadDirectory: downloadDirectory ?? this.downloadDirectory,
      isScanning: isScanning ?? this.isScanning,
    );
  }
}

class LocalMusicNotifier extends Notifier<LocalMusicState> {
  final Dio _downloadDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(minutes: 3),
    ),
  );

  @override
  LocalMusicState build() {
    ref.onDispose(_downloadDio.close);
    Future.microtask(_load);
    return const LocalMusicState();
  }

  Future<Directory?> _getDataDir() => AppPaths.getDataDir();

  Future<Directory?> getDownloadsDir() => AppPaths.getDownloadsDir();

  Future<void> _load() async {
    final dlDir = await getDownloadsDir();
    var folders = <String>[];
    var scanned = <SongItem>[];
    var downloaded = <DownloadedTrack>[];

    try {
      String? localRaw;
      String? dlRaw;
      if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
        final dataDir = await _getDataDir();
        if (dataDir != null) {
          final localFile = File(AppPaths.join(dataDir.path, 'local_music.json'));
          if (await localFile.exists()) {
            localRaw = await localFile.readAsString();
          }
          final dlFile = File(AppPaths.join(dataDir.path, 'downloads.json'));
          if (await dlFile.exists()) {
            dlRaw = await dlFile.readAsString();
          }
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        localRaw = prefs.getString('local_music_data');
        dlRaw = prefs.getString('downloaded_music_data');
      }

      if (localRaw != null && localRaw.isNotEmpty) {
        final map = jsonDecode(localRaw);
        if (map is Map<String, dynamic>) {
          folders = (map['folders'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList();
          scanned = (map['tracks'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SongItem.fromJson)
              .where((s) =>
                  s.localPath != null && File(s.localPath!).existsSync())
              .toList();
        }
      }

      if (dlRaw != null && dlRaw.isNotEmpty) {
        final list = jsonDecode(dlRaw);
        if (list is List) {
          downloaded = list
              .whereType<Map<String, dynamic>>()
              .map(DownloadedTrack.fromJson)
              .where((d) => d.filePath.isNotEmpty && File(d.filePath).existsSync())
              .toList();
        }
      }
    } catch (_) {}

    state = state.copyWith(
      scannedFolders: folders,
      scannedTracks: scanned,
      downloadedTracks: downloaded,
      downloadDirectory: dlDir?.path ?? '',
    );
  }

  Future<void> _persistLocalMusic() async {
    try {
      final encoded = jsonEncode({
        'folders': state.scannedFolders,
        'tracks': state.scannedTracks.map((s) => s.toJson()).toList(),
      });
      if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
        final dataDir = await _getDataDir();
        if (dataDir != null) {
          await File(AppPaths.join(dataDir.path, 'local_music.json'))
              .writeAsString(encoded);
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('local_music_data', encoded);
      }
    } catch (_) {}
  }

  Future<void> _persistDownloads() async {
    try {
      final encoded = jsonEncode(
        state.downloadedTracks.map((d) => d.toJson()).toList(),
      );
      if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
        final dataDir = await _getDataDir();
        if (dataDir != null) {
          await File(AppPaths.join(dataDir.path, 'downloads.json'))
              .writeAsString(encoded);
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('downloaded_music_data', encoded);
      }
    } catch (_) {}
  }

  Future<({bool ok, String message})> pickAndScanFolder() async {
    if (Platform.isAndroid) {
      final picked = await AndroidSystemService.pickFolder();
      if (picked != null && picked.isNotEmpty) {
        return scanFolder(picked);
      }
      return scanAndroidDeviceAudio();
    }
    final picked = await WindowsSystemService.pickFolder(
      title: '选择要扫描导入的本地音乐文件夹',
    );
    if (picked == null) {
      return (ok: false, message: '');
    }
    return scanFolder(picked);
  }

  Future<({bool ok, String message})> scanAndroidDeviceAudio() async {
    if (!Platform.isAndroid) {
      return (ok: false, message: '仅支持在 Android 设备使用媒体库扫描');
    }
    state = state.copyWith(isScanning: true);
    try {
      final result = await AndroidSystemService.scanDeviceAudio();
      if (!result.granted) {
        state = state.copyWith(isScanning: false);
        return (
          ok: false,
          message: result.error ?? '请授予读取设备音频权限后再扫描本地音乐',
        );
      }

      final mergedByPath = <String, SongItem>{
        for (final t in state.scannedTracks)
          if (t.localPath != null) t.localPath!.toLowerCase(): t,
      };
      for (final track in result.tracks) {
        final p = track.localPath?.toLowerCase();
        if (p != null && p.isNotEmpty) {
          mergedByPath[p] = track;
        }
      }
      final merged = mergedByPath.values.toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(scannedTracks: merged, isScanning: false);
      await _persistLocalMusic();
      return (
        ok: true,
        message: '扫描完成，发现 ${result.tracks.length} 首手机音频（当前共 ${merged.length} 首）',
      );
    } catch (e) {
      state = state.copyWith(isScanning: false);
      return (ok: false, message: '扫描手机音乐失败: $e');
    }
  }

  Future<({bool ok, String message})> scanFolder(String folderPath) async {
    final trimmed = folderPath.trim();
    if (trimmed.isEmpty) {
      return (ok: false, message: '文件夹路径不能为空');
    }
    final dir = Directory(trimmed);
    if (!await dir.exists()) {
      return (ok: false, message: '找不到文件夹：$trimmed');
    }

    final folders = List<String>.from(state.scannedFolders);
    if (!folders.any((f) => f.toLowerCase() == trimmed.toLowerCase())) {
      folders.add(trimmed);
    }
    state = state.copyWith(scannedFolders: folders);
    return rescanAll();
  }

  Future<({bool ok, String message})> rescanAll() async {
    if (Platform.isAndroid && state.scannedFolders.isEmpty) {
      return scanAndroidDeviceAudio();
    }
    if (state.scannedFolders.isEmpty) {
      state = state.copyWith(scannedTracks: const [], isScanning: false);
      await _persistLocalMusic();
      return (ok: true, message: '尚未添加本地扫描文件夹');
    }

    state = state.copyWith(isScanning: true);
    final seenPaths = <String>{};
    final tracks = <SongItem>[];

    try {
      for (final folder in state.scannedFolders) {
        final root = Directory(folder);
        if (!await root.exists()) continue;
        await for (final entity in root.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is! File) continue;
          if (!LocalTagParser.isSupportedAudioFile(entity.path)) continue;
          final key = entity.path.toLowerCase();
          if (!seenPaths.add(key)) continue;
          final song = await LocalTagParser.buildSongFromFile(entity);
          tracks.add(song);
        }
      }
      if (Platform.isAndroid) {
        final mediaStoreRes = await AndroidSystemService.scanDeviceAudio();
        if (mediaStoreRes.granted) {
          for (final t in mediaStoreRes.tracks) {
            final key = t.localPath?.toLowerCase() ?? '';
            if (key.isNotEmpty && seenPaths.add(key)) {
              tracks.add(t);
            }
          }
        }
      }
      tracks.sort((a, b) => a.name.compareTo(b.name));
      state = state.copyWith(scannedTracks: tracks, isScanning: false);
      await _persistLocalMusic();
      return (
        ok: true,
        message: '扫描完成，共导入 ${tracks.length} 首本地歌曲',
      );
    } catch (e) {
      state = state.copyWith(isScanning: false);
      return (ok: false, message: '扫描本地音乐失败: $e');
    }
  }

  Future<void> removeFolder(String folderPath) async {
    final nextFolders = state.scannedFolders
        .where((f) => f.toLowerCase() != folderPath.toLowerCase())
        .toList();
    state = state.copyWith(scannedFolders: nextFolders);
    await rescanAll();
  }

  Future<void> removeScannedTrack(int songId) async {
    final nextTracks =
        state.scannedTracks.where((t) => t.id != songId).toList();
    state = state.copyWith(scannedTracks: nextTracks);
    await _persistLocalMusic();
  }

  String _sanitizeFilename(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'track' : cleaned;
  }

  String? getDownloadedFilePath(int songId, {String? uniqueKey}) {
    if (uniqueKey != null) {
      for (final d in state.downloadedTracks) {
        if (d.song.uniqueKey == uniqueKey && File(d.filePath).existsSync()) {
          return d.filePath;
        }
      }
    }
    for (final d in state.downloadedTracks) {
      if (d.song.id == songId && File(d.filePath).existsSync()) {
        return d.filePath;
      }
    }
    return null;
  }

  Future<({bool ok, String message})> downloadSong(
    SongItem song, {
    AudioQuality? quality,
  }) async {
    if (song.isLocal) {
      return (ok: false, message: '「${song.name}」已是本地文件');
    }
    if (state.activeDownloads.containsKey(song.id)) {
      return (ok: false, message: '「${song.name}」正在下载中');
    }

    final dlDir = await getDownloadsDir();
    if (dlDir == null) {
      return (ok: false, message: '无法创建本地下载目录');
    }

    final targetQuality =
        quality ?? ref.read(playerProvider).preferredQuality;

    final nextActive = Map<int, double>.from(state.activeDownloads);
    nextActive[song.id] = 0.0;
    state = state.copyWith(
      activeDownloads: nextActive,
      downloadDirectory: dlDir.path,
    );

    try {
      final info = await MusicPlatformService.instance.getSongUrlInfo(
        song,
        quality: targetQuality,
      );
      if (info == null) {
        return (
          ok: false,
          message: '无法下载「${song.name}」（可能需要 VIP 或暂无版权音源）',
        );
      }

      final ext = info.type.toLowerCase().contains('flac')
          ? 'flac'
          : (info.type.toLowerCase().contains('m4a') ? 'm4a' : 'mp3');
      final baseName =
          '${_sanitizeFilename(song.name)} - ${_sanitizeFilename(song.artistNames)} [${song.platform.code}·${info.level}]';
      final destPath = AppPaths.join(dlDir.path, '$baseName.$ext');
      final partPath = '$destPath.part';

      await _downloadDio.download(
        info.url,
        partPath,
        options: Options(
          headers: <String, String>{
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            if (song.platform == MusicPlatform.netease)
              'Referer': 'https://music.163.com/',
            ...info.headers,
          },
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final map = Map<int, double>.from(state.activeDownloads);
            if (map.containsKey(song.id)) {
              map[song.id] = (received / total).clamp(0.0, 1.0);
              state = state.copyWith(activeDownloads: map);
            }
          }
        },
      );

      final destFile = File(destPath);
      if (await destFile.exists()) {
        await destFile.delete();
      }
      final partFile = File(partPath);
      await partFile.rename(destPath);
      final size = await File(destPath).length();

      final savedSong = song.copyWith(localPath: destPath);
      final entry = DownloadedTrack(
        song: savedSong,
        filePath: destPath,
        qualityLabel: info.badgeLabel,
        fileSizeBytes: size,
        downloadedAt: DateTime.now(),
      );

      final nextDownloaded = state.downloadedTracks
          .where((d) => d.song.uniqueKey != song.uniqueKey)
          .toList();
      nextDownloaded.insert(0, entry);
      state = state.copyWith(downloadedTracks: nextDownloaded);
      await _persistDownloads();

      return (
        ok: true,
        message: '已下载到本地：${song.name} (${info.badgeLabel})',
      );
    } catch (e) {
      return (ok: false, message: '下载失败「${song.name}」: $e');
    } finally {
      final next = Map<int, double>.from(state.activeDownloads);
      next.remove(song.id);
      state = state.copyWith(activeDownloads: next);
    }
  }

  Future<void> deleteDownloadedTrack(int songId) async {
    final target = state.downloadedTracks.where((d) => d.song.id == songId);
    for (final d in target) {
      try {
        final f = File(d.filePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    state = state.copyWith(
      downloadedTracks:
          state.downloadedTracks.where((d) => d.song.id != songId).toList(),
    );
    await _persistDownloads();
  }
}

final localMusicProvider =
    NotifierProvider<LocalMusicNotifier, LocalMusicState>(
  LocalMusicNotifier.new,
);

/// Downloaded song keys for list badges. Unlike [localMusicProvider] this does
/// not notify for every percent of download progress.
final downloadedSongKeysProvider = Provider<Set<String>>(
  (ref) => ref.watch(localMusicProvider.select((s) => s.downloadedKeys)),
);
