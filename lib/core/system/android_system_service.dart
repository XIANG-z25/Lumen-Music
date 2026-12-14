import 'dart:io';

import 'package:flutter/services.dart';

import '../../models/music_models.dart';
import '../audio/local_tag_parser.dart';

class AndroidSystemService {
  AndroidSystemService._();

  static const MethodChannel _channel =
      MethodChannel('com.lumenmusic/android_system');

  static Future<({bool granted, List<SongItem> tracks, String? error})>
      scanDeviceAudio() async {
    if (!Platform.isAndroid) {
      return (granted: false, tracks: const <SongItem>[], error: null);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'scanMediaAudio',
      );
      if (raw == null) {
        return (granted: false, tracks: const <SongItem>[], error: '未获取到结果');
      }
      final granted = raw['granted'] == true;
      final error = raw['error']?.toString();
      final list = raw['tracks'] as List<dynamic>? ?? const [];
      final tracks = <SongItem>[];
      for (final item in list) {
        if (item is! Map) continue;
        final path = item['path']?.toString() ?? '';
        if (path.isEmpty || !LocalTagParser.isSupportedAudioFile(path)) {
          continue;
        }
        final title = item['title']?.toString().trim();
        final artist = item['artist']?.toString().trim();
        final album = item['album']?.toString().trim();
        final durationMs = (item['durationMs'] as num?)?.toInt() ?? 0;

        tracks.add(
          SongItem(
            id: LocalTagParser.stableLocalSongId(path),
            name: (title != null && title.isNotEmpty)
                ? title
                : path.split('/').last,
            artists: [
              ArtistItem(
                id: 0,
                name: (artist != null && artist.isNotEmpty && artist != '<unknown>')
                    ? artist
                    : '本地音频',
              ),
            ],
            album: AlbumItem(
              id: 0,
              name: (album != null && album.isNotEmpty) ? album : '本地音乐',
              picUrl: '',
            ),
            duration: Duration(milliseconds: durationMs),
            localPath: path,
          ),
        );
      }
      return (granted: granted, tracks: tracks, error: error);
    } catch (e) {
      return (
        granted: false,
        tracks: const <SongItem>[],
        error: '扫描系统音频失败: $e',
      );
    }
  }

  static Future<String?> pickFolder() async {
    if (!Platform.isAndroid) return null;
    try {
      final path = await _channel.invokeMethod<String>('pickFolder');
      if (path == null || path.trim().isEmpty) return null;
      return path.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openUrl(String url) async {
    if (!Platform.isAndroid || url.trim().isEmpty) return false;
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

class AndroidAudioService {
  AndroidAudioService._();

  static final AndroidAudioService instance = AndroidAudioService._();

  static const MethodChannel _channel =
      MethodChannel('com.lumenmusic/android_media');

  bool _initialized = false;
  VoidCallback? _onOpenNowPlaying;
  bool _pendingOpenNowPlaying = false;

  void setOpenNowPlayingHandler(VoidCallback? handler) {
    _onOpenNowPlaying = handler;
    if (handler != null && _pendingOpenNowPlaying) {
      _pendingOpenNowPlaying = false;
      handler();
    }
  }

  void init({
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function() onTogglePlayPause,
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    required Future<void> Function(Duration position) onSeekTo,
  }) {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'play':
          await onPlay();
        case 'pause':
          await onPause();
        case 'togglePlayPause':
          await onTogglePlayPause();
        case 'next':
          await onNext();
        case 'previous':
          await onPrevious();
        case 'seekTo':
          final ms = (call.arguments as num?)?.toInt() ?? 0;
          await onSeekTo(Duration(milliseconds: ms));
        case 'openNowPlaying':
          final handler = _onOpenNowPlaying;
          if (handler != null) {
            handler();
          } else {
            _pendingOpenNowPlaying = true;
          }
      }
    });
  }

  Future<void> updateNowPlaying({
    required SongItem song,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updateNowPlaying', {
        'songId': song.id,
        'title': song.name,
        'artist': song.artistNames,
        'album': song.album.name,
        'coverUrl': song.coverUrl,
        'isPlaying': isPlaying,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
      });
    } catch (_) {}
  }

  Future<void> stopService() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopService');
    } catch (_) {}
  }
}
