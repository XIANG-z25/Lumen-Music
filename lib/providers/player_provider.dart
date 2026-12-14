import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/music_platform_service.dart';
import '../core/audio/windows_mci_player.dart';
import '../core/audio/windows_mpv_player.dart';
import '../core/system/android_system_service.dart';
import '../core/system/app_paths.dart';
import '../models/music_models.dart';
import 'local_music_provider.dart';
import 'recent_play_provider.dart';

enum PlayRepeatMode { off, all, one }

class PlayerState {
  final List<SongItem> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final double volume;
  final bool isMuted;
  final bool isShuffled;
  final PlayRepeatMode repeatMode;
  final AudioQuality preferredQuality;
  final String? actualQualityLabel;
  final List<LyricLine> lyrics;
  final bool isPureMusic;
  final int completedCount;
  final String? loadingStatus;
  final String? errorMessage;

  const PlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 0.85,
    this.isMuted = false,
    this.isShuffled = false,
    this.repeatMode = PlayRepeatMode.all,
    this.preferredQuality = AudioQuality.lossless,
    this.actualQualityLabel,
    this.lyrics = const [],
    this.isPureMusic = false,
    this.completedCount = 0,
    this.loadingStatus,
    this.errorMessage,
  });

  SongItem? get currentSong =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;

  int get activeLyricIndex {
    if (lyrics.isEmpty) return -1;
    final posMs = position.inMilliseconds + 150;
    var active = -1;
    for (var i = 0; i < lyrics.length; i++) {
      if (lyrics[i].timestamp.inMilliseconds <= posMs) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  PlayerState copyWith({
    List<SongItem>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    double? volume,
    bool? isMuted,
    bool? isShuffled,
    PlayRepeatMode? repeatMode,
    AudioQuality? preferredQuality,
    String? actualQualityLabel,
    bool clearQualityLabel = false,
    List<LyricLine>? lyrics,
    bool? isPureMusic,
    int? completedCount,
    String? loadingStatus,
    bool clearLoadingStatus = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      isMuted: isMuted ?? this.isMuted,
      isShuffled: isShuffled ?? this.isShuffled,
      repeatMode: repeatMode ?? this.repeatMode,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      actualQualityLabel: clearQualityLabel
          ? null
          : (actualQualityLabel ?? this.actualQualityLabel),
      lyrics: lyrics ?? this.lyrics,
      isPureMusic: isPureMusic ?? this.isPureMusic,
      completedCount: completedCount ?? this.completedCount,
      loadingStatus:
          clearLoadingStatus ? null : (loadingStatus ?? this.loadingStatus),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PlayerNotifier extends Notifier<PlayerState> {
  Player? _mediaKitPlayer;
  WindowsMpvPlayer? _winMpvPlayer;
  WindowsMciPlayer? _winMciPlayer;
  final Dio _downloadDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 90),
    ),
  );
  final _platformService = MusicPlatformService.instance;
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _initialized = false;
  bool _disposedForExit = false;
  int _playRequestId = 0;
  CancelToken? _activeDownloadCancel;
  DateTime _lastAndroidSync = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastSyncedSongKey;
  bool? _lastSyncedPlaying;

  @override
  PlayerState build() {
    if (!_initialized) {
      _initialized = true;
      if (Platform.isWindows) {
        try {
          _winMpvPlayer = WindowsMpvPlayer();
          _bindWindowsMpvStreams();
        } catch (e) {
          unawaited(_log('WindowsMpvPlayer init failed, fallback to MCI: $e'));
          _winMciPlayer = WindowsMciPlayer();
          _bindWindowsMciStreams();
        }
      } else {
        _mediaKitPlayer = Player(
          configuration: const PlayerConfiguration(osc: false),
        );
        _bindMediaKitStreams();
        if (Platform.isAndroid) {
          AndroidAudioService.instance.init(
            onPlay: resumePlayback,
            onPause: pausePlayback,
            onTogglePlayPause: togglePlayPause,
            onNext: next,
            onPrevious: previous,
            onSeekTo: seek,
          );
        }
      }
      unawaited(_loadSavedQuality());
      ref.onDispose(() {
        for (final sub in _subs) {
          sub.cancel();
        }
        _activeDownloadCancel?.cancel('disposed');
        _winMpvPlayer?.dispose();
        _winMciPlayer?.dispose();
        _mediaKitPlayer?.dispose();
        _downloadDio.close();
      });
    }
    return const PlayerState();
  }

  Future<void> _loadSavedQuality() async {
    try {
      if (Platform.isWindows) {
        final file = File(
          '${File(Platform.resolvedExecutable).parent.path}\\data\\settings.json',
        );
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            final q = AudioQuality.fromApiValue(
              decoded['audioQuality']?.toString(),
            );
            state = state.copyWith(preferredQuality: q);
          }
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        final q = AudioQuality.fromApiValue(prefs.getString('audioQuality'));
        state = state.copyWith(preferredQuality: q);
      }
    } catch (_) {}
  }

  Future<void> _saveQuality(AudioQuality q) async {
    try {
      if (Platform.isWindows) {
        final dir = Directory(
          '${File(Platform.resolvedExecutable).parent.path}\\data',
        );
        if (!await dir.exists()) await dir.create(recursive: true);
        final file = File('${dir.path}\\settings.json');
        Map<String, dynamic> map = {};
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            map = Map<String, dynamic>.from(decoded);
          }
        }
        map['audioQuality'] = q.apiValue;
        await file.writeAsString(jsonEncode(map));
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('audioQuality', q.apiValue);
      }
    } catch (_) {}
  }

  Future<void> setPreferredQuality(AudioQuality quality) async {
    if (state.preferredQuality == quality) return;
    state = state.copyWith(preferredQuality: quality);
    await _saveQuality(quality);
    if (state.currentSong != null) {
      await _loadAndPlayIndex(state.currentIndex);
    }
  }

  void _bindWindowsMpvStreams() {
    final wp = _winMpvPlayer!;
    _subs.add(
      wp.onPlayingChanged.listen((playing) {
        state = state.copyWith(isPlaying: playing, isBuffering: false);
      }),
    );
    _subs.add(
      wp.onPositionChanged.listen((pos) {
        state = state.copyWith(position: pos);
      }),
    );
    _subs.add(
      wp.onDurationChanged.listen((dur) {
        if (dur > Duration.zero) {
          state = state.copyWith(duration: dur);
        }
      }),
    );
    _subs.add(
      wp.onCompleted.listen((_) {
        _handleTrackCompleted();
      }),
    );
  }

  void _bindWindowsMciStreams() {
    final wp = _winMciPlayer!;
    _subs.add(
      wp.onPlayingChanged.listen((playing) {
        state = state.copyWith(isPlaying: playing, isBuffering: false);
      }),
    );
    _subs.add(
      wp.onPositionChanged.listen((pos) {
        state = state.copyWith(position: pos);
      }),
    );
    _subs.add(
      wp.onDurationChanged.listen((dur) {
        if (dur > Duration.zero) {
          state = state.copyWith(duration: dur);
        }
      }),
    );
    _subs.add(
      wp.onCompleted.listen((_) {
        _handleTrackCompleted();
      }),
    );
  }

  void _syncAndroidNotification({bool force = false}) {
    if (!Platform.isAndroid) return;
    final song = state.currentSong;
    if (song == null) return;
    final now = DateTime.now();
    if (!force &&
        _lastSyncedSongKey == song.uniqueKey &&
        _lastSyncedPlaying == state.isPlaying &&
        now.difference(_lastAndroidSync).inSeconds < 4) {
      return;
    }
    _lastAndroidSync = now;
    _lastSyncedSongKey = song.uniqueKey;
    _lastSyncedPlaying = state.isPlaying;
    unawaited(
      AndroidAudioService.instance.updateNowPlaying(
        song: song,
        isPlaying: state.isPlaying,
        position: state.position,
        duration: state.duration,
      ),
    );
  }

  void _bindMediaKitStreams() {
    final mp = _mediaKitPlayer!;
    _subs.add(
      mp.stream.playing.listen((playing) {
        state = state.copyWith(isPlaying: playing);
        _syncAndroidNotification(force: true);
      }),
    );
    _subs.add(
      mp.stream.buffering.listen((buffering) {
        state = state.copyWith(isBuffering: buffering);
      }),
    );
    _subs.add(
      mp.stream.position.listen((pos) {
        state = state.copyWith(position: pos);
        _syncAndroidNotification();
      }),
    );
    _subs.add(
      mp.stream.duration.listen((dur) {
        if (dur > Duration.zero) {
          state = state.copyWith(duration: dur);
          _syncAndroidNotification(force: true);
        }
      }),
    );
    _subs.add(
      mp.stream.completed.listen((completed) {
        if (completed) {
          _handleTrackCompleted();
        }
      }),
    );
    _subs.add(
      mp.stream.error.listen((err) {
        if (err.isNotEmpty) {
          state = state.copyWith(
            isBuffering: false,
            isPlaying: false,
            errorMessage: '播放器错误: $err',
          );
        }
      }),
    );
  }

  Future<void> playQueue(List<SongItem> songs, {int initialIndex = 0}) async {
    if (songs.isEmpty) return;
    final safeIndex = initialIndex.clamp(0, songs.length - 1);
    state = state.copyWith(
      queue: List<SongItem>.from(songs),
      currentIndex: safeIndex,
      clearError: true,
    );
    await _loadAndPlayIndex(safeIndex);
  }

  Future<void> playSong(SongItem song) async {
    final existingIdx =
        state.queue.indexWhere((s) => s.uniqueKey == song.uniqueKey);
    if (existingIdx != -1) {
      await _loadAndPlayIndex(existingIdx);
      return;
    }
    final nextQueue = List<SongItem>.from(state.queue);
    final insertIdx = (state.currentIndex + 1).clamp(0, nextQueue.length);
    nextQueue.insert(insertIdx, song);
    state = state.copyWith(queue: nextQueue, currentIndex: insertIdx);
    await _loadAndPlayIndex(insertIdx);
  }

  Future<String> playNext(SongItem song) async {
    if (state.queue.isEmpty || state.currentIndex < 0) {
      await playQueue([song]);
      return '开始播放「${song.name}」';
    }
    if (state.currentSong?.uniqueKey == song.uniqueKey) {
      return '当前正在播放「${song.name}」';
    }
    final nextQueue = List<SongItem>.from(state.queue);
    var curIdx = state.currentIndex;
    final existingIdx =
        nextQueue.indexWhere((s) => s.uniqueKey == song.uniqueKey);
    if (existingIdx != -1) {
      nextQueue.removeAt(existingIdx);
      if (existingIdx < curIdx) {
        curIdx--;
      }
    }
    final insertIdx = (curIdx + 1).clamp(0, nextQueue.length);
    nextQueue.insert(insertIdx, song);
    state = state.copyWith(queue: nextQueue, currentIndex: curIdx);
    return '已将「${song.name}」设为下一首播放';
  }

  Future<String> addToQueue(SongItem song) async {
    if (state.queue.isEmpty) {
      await playQueue([song]);
      return '开始播放「${song.name}」';
    }
    if (state.queue.any((s) => s.uniqueKey == song.uniqueKey)) {
      return '「${song.name}」已在待播清单中';
    }
    final nextQueue = List<SongItem>.from(state.queue)..add(song);
    state = state.copyWith(queue: nextQueue);
    return '已添加到待播清单';
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _loadAndPlayIndex(index);
  }

  Future<Directory> _getWindowsDataDir() async {
    return (await AppPaths.getAudioCacheDir()) ?? Directory.systemTemp;
  }

  Future<void> _log(String msg) async {
    if (!Platform.isWindows) return;
    try {
      final dir = Directory(
        '${File(Platform.resolvedExecutable).parent.path}\\data',
      );
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}\\player.log');
      await file.writeAsString(
        '[${DateTime.now().toIso8601String()}] $msg\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  }

  Future<void> disposeAudioForExit() async {
    _disposedForExit = true;
    ++_playRequestId;
    _activeDownloadCancel?.cancel('app_exit');
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    _winMpvPlayer?.dispose();
    _winMpvPlayer = null;
    _winMciPlayer?.dispose();
    _winMciPlayer = null;
    await _mediaKitPlayer?.dispose();
    _mediaKitPlayer = null;
    state = state.copyWith(isPlaying: false, isBuffering: false);
  }

  Future<void> _playLocalFile(String filePath) async {
    if (_disposedForExit) return;
    if (_winMpvPlayer != null) {
      await _winMpvPlayer!.playFile(filePath);
      _winMpvPlayer!.setVolume(state.isMuted ? 0 : state.volume);
    } else if (_winMciPlayer != null) {
      await _winMciPlayer!.playFile(filePath);
      _winMciPlayer!.setVolume(state.isMuted ? 0 : state.volume);
    } else {
      await _mediaKitPlayer!.open(Media(filePath), play: true);
      await _mediaKitPlayer!.setVolume(state.isMuted ? 0 : state.volume * 100);
    }
  }

  Future<void> _loadAndPlayIndex(int index, {int skipFailures = 0}) async {
    if (_disposedForExit || index < 0 || index >= state.queue.length) return;
    final reqId = ++_playRequestId;
    _activeDownloadCancel?.cancel('superseded');
    final cancelToken = CancelToken();
    _activeDownloadCancel = cancelToken;

    final song = state.queue[index];
    state = state.copyWith(
      currentIndex: index,
      position: Duration.zero,
      duration: song.duration,
      isBuffering: true,
      loadingStatus: '正在加载...',
      clearQualityLabel: true,
      lyrics: const [],
      isPureMusic: false,
      clearError: true,
    );

    if (!song.isLocal && song.hasIdentity) {
      unawaited(_loadLyrics(song));
    }

    try {
      // 1. Direct local file playback (scanned or embedded localPath)
      if (song.localPath != null &&
          song.localPath!.isNotEmpty &&
          await File(song.localPath!).exists()) {
        if (reqId != _playRequestId) return;
        final lower = song.localPath!.toLowerCase();
        state = state.copyWith(
          actualQualityLabel: lower.endsWith('.flac') ? '本地无损' : '本地音频',
          clearLoadingStatus: true,
        );
        await _playLocalFile(song.localPath!);
        ref.recordSongPlayed(song);
        return;
      }

      // 2. Previously downloaded track on disk
      final downloadedPath = ref
          .read(localMusicProvider.notifier)
          .getDownloadedFilePath(song.id, uniqueKey: song.uniqueKey);
      if (downloadedPath != null && await File(downloadedPath).exists()) {
        if (reqId != _playRequestId) return;
        state = state.copyWith(
          actualQualityLabel:
              downloadedPath.toLowerCase().endsWith('.flac') ? '已下载无损' : '已下载',
          clearLoadingStatus: true,
        );
        await _playLocalFile(downloadedPath);
        ref.recordSongPlayed(song);
        return;
      }

      // 3. Remote stream + atomic .part cache across platforms
      state = state.copyWith(loadingStatus: '正在获取音源...');
      final requested = _winMpvPlayer != null || !Platform.isWindows
          ? state.preferredQuality
          : AudioQuality.exhigh;
      final info = await _platformService.getSongUrlInfo(
        song,
        quality: requested,
      );
      if (reqId != _playRequestId) return;

      await _log(
        'platform=${song.platform.code} key=${song.uniqueKey} name=${song.name} level=${info?.level} type=${info?.type} br=${info?.bitrate}',
      );
      if (info == null) {
        if (state.queue.length > 1 &&
            skipFailures < 2 &&
            skipFailures + 1 < state.queue.length) {
          final nextIdx = (index + 1) % state.queue.length;
          await _loadAndPlayIndex(nextIdx, skipFailures: skipFailures + 1);
          return;
        }
        state = state.copyWith(
          isBuffering: false,
          isPlaying: false,
          clearLoadingStatus: true,
          errorMessage: '无法获取「${song.name}」的播放地址（可能需要 VIP 或版权受限）',
        );
        return;
      }

      state = state.copyWith(actualQualityLabel: info.badgeLabel);
      final safeCacheId =
          song.uniqueKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final streamHeaders = <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        if (song.platform == MusicPlatform.netease)
          'Referer': 'https://music.163.com/',
        ...info.headers,
      };

      if (Platform.isWindows) {
        final cacheDir = await _getWindowsDataDir();
        final ext = info.type.toLowerCase().contains('flac')
            ? 'flac'
            : (info.type.toLowerCase().contains('m4a') ? 'm4a' : 'mp3');
        final localFile = File('${cacheDir.path}\\${safeCacheId}_${info.level}.$ext');
        if (!await localFile.exists() || await localFile.length() == 0) {
          final partFile = File('${localFile.path}.part');
          if (await partFile.exists()) {
            try {
              await partFile.delete();
            } catch (_) {}
          }
          state = state.copyWith(loadingStatus: '正在缓冲音频...');
          await _downloadDio.download(
            info.url,
            partFile.path,
            cancelToken: cancelToken,
            options: Options(headers: streamHeaders),
            onReceiveProgress: (received, total) {
              if (reqId != _playRequestId || total <= 0) return;
              final pct = (received * 100 / total).round().clamp(0, 100);
              state = state.copyWith(loadingStatus: '缓冲中 $pct%');
            },
          );
          if (reqId != _playRequestId) {
            try {
              if (await partFile.exists()) await partFile.delete();
            } catch (_) {}
            return;
          }
          if (await localFile.exists()) {
            await localFile.delete();
          }
          await partFile.rename(localFile.path);
        }
        if (reqId != _playRequestId) return;
        state = state.copyWith(clearLoadingStatus: true);
        await _playLocalFile(localFile.path);
        ref.recordSongPlayed(song);
      } else {
        final cacheDir = await AppPaths.getAudioCacheDir();
        final ext = info.type.toLowerCase().contains('flac')
            ? 'flac'
            : (info.type.toLowerCase().contains('m4a') ? 'm4a' : 'mp3');
        if (cacheDir != null) {
          final cachedFile = File(
            AppPaths.join(cacheDir.path, '${safeCacheId}_${info.level}.$ext'),
          );
          if (await cachedFile.exists() && await cachedFile.length() > 0) {
            if (reqId != _playRequestId) return;
            state = state.copyWith(clearLoadingStatus: true);
            await _playLocalFile(cachedFile.path);
            _syncAndroidNotification(force: true);
            ref.recordSongPlayed(song);
            return;
          }
        }
        state = state.copyWith(clearLoadingStatus: true);
        await _mediaKitPlayer!.open(
          Media(
            info.url,
            httpHeaders: streamHeaders,
          ),
          play: true,
        );
        await _mediaKitPlayer!.setVolume(state.isMuted ? 0 : state.volume * 100);
        _syncAndroidNotification(force: true);
        ref.recordSongPlayed(song);
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e) || reqId != _playRequestId) {
        return;
      }
      await _log('playback error for ${song.uniqueKey}: $e');
      state = state.copyWith(
        isBuffering: false,
        isPlaying: false,
        clearLoadingStatus: true,
        errorMessage: '播放失败: $e',
      );
    } catch (e) {
      if (reqId != _playRequestId) return;
      await _log('playback error for ${song.uniqueKey}: $e');
      state = state.copyWith(
        isBuffering: false,
        isPlaying: false,
        clearLoadingStatus: true,
        errorMessage: '播放失败: $e',
      );
    }
  }

  Future<void> _loadLyrics(SongItem song) async {
    try {
      final res = await _platformService.getLyric(song);
      if (state.currentSong?.uniqueKey == song.uniqueKey) {
        state = state.copyWith(
          lyrics: res.lines,
          isPureMusic: res.isPureMusic,
        );
      }
    } catch (_) {}
  }

  void _handleTrackCompleted() {
    state = state.copyWith(completedCount: state.completedCount + 1);
    if (state.repeatMode == PlayRepeatMode.one) {
      seek(Duration.zero);
      if (_winMpvPlayer != null) {
        _winMpvPlayer!.resume();
      } else if (_winMciPlayer != null) {
        _winMciPlayer!.resume();
      } else {
        _mediaKitPlayer?.play();
      }
      return;
    }
    next();
  }

  Future<void> resumePlayback() async {
    if (state.currentSong == null) return;
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.resume();
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.resume();
    } else {
      await _mediaKitPlayer?.play();
    }
  }

  Future<void> pausePlayback() async {
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.pause();
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.pause();
    } else {
      await _mediaKitPlayer?.pause();
    }
  }

  Future<void> adjustVolume(double delta) async {
    final base = state.isMuted ? 0.0 : state.volume;
    await setVolume((base + delta).clamp(0.0, 1.0));
  }

  Future<void> togglePlayPause() async {
    if (state.currentSong == null) return;
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.togglePlayPause();
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.togglePlayPause();
    } else {
      await _mediaKitPlayer?.playOrPause();
    }
  }

  Future<void> seek(Duration position) async {
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.seek(position);
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.seek(position);
    } else {
      await _mediaKitPlayer?.seek(position);
    }
    state = state.copyWith(position: position);
    _syncAndroidNotification(force: true);
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    int nextIndex;
    if (state.isShuffled && state.queue.length > 1) {
      final rng = Random();
      do {
        nextIndex = rng.nextInt(state.queue.length);
      } while (nextIndex == state.currentIndex);
    } else if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == PlayRepeatMode.all) {
      nextIndex = 0;
    } else {
      if (_winMpvPlayer != null) {
        _winMpvPlayer!.pause();
      } else if (_winMciPlayer != null) {
        _winMciPlayer!.pause();
      } else {
        await _mediaKitPlayer?.pause();
      }
      return;
    }
    await _loadAndPlayIndex(nextIndex);
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 4) {
      await seek(Duration.zero);
      return;
    }
    final prevIndex = state.currentIndex > 0
        ? state.currentIndex - 1
        : state.queue.length - 1;
    await _loadAndPlayIndex(prevIndex);
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.setVolume(clamped);
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.setVolume(clamped);
    } else {
      await _mediaKitPlayer?.setVolume(clamped * 100);
    }
    state = state.copyWith(volume: clamped, isMuted: clamped == 0);
  }

  Future<void> toggleMute() async {
    if (state.isMuted) {
      final restored = state.volume > 0 ? state.volume : 0.7;
      if (_winMpvPlayer != null) {
        _winMpvPlayer!.setVolume(restored);
      } else if (_winMciPlayer != null) {
        _winMciPlayer!.setVolume(restored);
      } else {
        await _mediaKitPlayer?.setVolume(restored * 100);
      }
      state = state.copyWith(isMuted: false, volume: restored);
    } else {
      if (_winMpvPlayer != null) {
        _winMpvPlayer!.setVolume(0);
      } else if (_winMciPlayer != null) {
        _winMciPlayer!.setVolume(0);
      } else {
        await _mediaKitPlayer?.setVolume(0);
      }
      state = state.copyWith(isMuted: true);
    }
  }

  void toggleShuffle() {
    state = state.copyWith(isShuffled: !state.isShuffled);
  }

  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      PlayRepeatMode.off => PlayRepeatMode.all,
      PlayRepeatMode.all => PlayRepeatMode.one,
      PlayRepeatMode.one => PlayRepeatMode.off,
    };
    state = state.copyWith(repeatMode: nextMode);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);
