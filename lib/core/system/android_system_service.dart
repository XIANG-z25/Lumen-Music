import 'dart:io';

import 'package:flutter/services.dart';

import '../../models/music_models.dart';
import '../../models/settings_models.dart';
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
  VoidCallback? _onUnlockDesktopLyrics;
  void Function(bool enabled)? _onSetDesktopLyricsEnabled;
  VoidCallback? _onAudioDevicesChanged;
  bool _pendingOpenNowPlaying = false;

  void setOpenNowPlayingHandler(VoidCallback? handler) {
    _onOpenNowPlaying = handler;
    if (handler != null && _pendingOpenNowPlaying) {
      _pendingOpenNowPlaying = false;
      handler();
    }
  }

  void setUnlockDesktopLyricsHandler(VoidCallback? handler) {
    _onUnlockDesktopLyrics = handler;
  }

  void setDesktopLyricsEnabledHandler(void Function(bool enabled)? handler) {
    _onSetDesktopLyricsEnabled = handler;
  }

  void setAudioDevicesChangedHandler(VoidCallback? handler) {
    _onAudioDevicesChanged = handler;
  }

  void init({
    required Future<void> Function() onPlay,
    required Future<void> Function() onPause,
    required Future<void> Function() onTogglePlayPause,
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    required Future<void> Function(Duration position) onSeekTo,
    Future<void> Function(bool ducked)? onAudioFocusDuck,
    Future<List<Map<String, Object?>>> Function(String list)? onBrowse,
    Future<void> Function(String mediaId)? onPlayFromMediaId,
    Future<void> Function(bool liked)? onSetLiked,
    void Function(int loopMode)? onSetLoopMode,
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
        case 'audioFocusDuck':
          if (onAudioFocusDuck != null) {
            await onAudioFocusDuck(call.arguments == true);
          }
        case 'browse':
          return await onBrowse?.call(call.arguments.toString());
        case 'playFromMediaId':
          await onPlayFromMediaId?.call(call.arguments.toString());
        case 'setLiked':
          await onSetLiked?.call(call.arguments == true);
        case 'setLoopMode':
          onSetLoopMode?.call((call.arguments as num?)?.toInt() ?? 0);
        case 'openNowPlaying':
          final handler = _onOpenNowPlaying;
          if (handler != null) {
            handler();
          } else {
            _pendingOpenNowPlaying = true;
          }
        case 'unlockDesktopLyrics':
          _onUnlockDesktopLyrics?.call();
        case 'setDesktopLyricsEnabled':
          _onSetDesktopLyricsEnabled?.call(call.arguments == true);
        case 'audioDevicesChanged':
          _onAudioDevicesChanged?.call();
      }
      return null;
    });
  }

  Future<void> requestAudioFocus() => _invoke('requestAudioFocus');

  Future<void> abandonAudioFocus() => _invoke('abandonAudioFocus');

  Future<List<AudioOutputDevice>> getAudioOutputDevices() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'getAudioOutputDevices',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (m) => AudioOutputDevice(
              id: (m['id'] ?? 'auto').toString(),
              name: (m['name'] ?? '自动').toString(),
              kind: AudioOutputKind.fromId(m['kind']?.toString()),
              isConnected: m['connected'] != false,
              isActive: m['active'] == true,
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String> setAudioOutputRoute(String deviceId) async {
    if (!Platform.isAndroid) return 'unsupported';
    try {
      return await _channel.invokeMethod<String>('setAudioOutputRoute', {
            'deviceId': deviceId,
          }) ??
          'auto';
    } catch (_) {
      return 'error';
    }
  }

  Future<bool> openMediaOutputSwitcher() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openMediaOutputSwitcher') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Sends the current track and playback state; see `NowPlaying.kt` for keys.
  Future<void> updateNowPlaying(Map<String, Object?> fields) =>
      _invoke('updateNowPlaying', fields);

  Future<void> stopService() => _invoke('stopService');

  /// Leaves the app like the Home button, keeping the engine and playback alive.
  Future<void> moveTaskToBack() => _invoke('moveTaskToBack');

  /// Ends the whole process. Playback must have been disposed already.
  Future<void> exitApp() => _invoke('exitApp');

  Future<void> setRefreshRateMode(RefreshRateMode mode) =>
      _invoke('setRefreshRateMode', {'mode': mode.id});

  /// Highest refresh rate the display offers at its current resolution.
  Future<double?> maxRefreshRate() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<double>('maxRefreshRate');
    } catch (_) {
      return null;
    }
  }

  /// Whether the system shows its own media card for this app (vivo phones).
  Future<bool> hasSystemMediaCard() => _ask('hasSystemMediaCard');

  /// Opens the system settings of the line that is left when the notification
  /// has no player. Returns false if the system has no such page.
  Future<bool> openQuietNotificationSettings() =>
      _ask('openQuietNotificationSettings');

  Future<bool> _ask(String method) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {}
  }
}
