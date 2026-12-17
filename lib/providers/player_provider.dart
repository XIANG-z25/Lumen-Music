import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/music_platform_service.dart';
import '../core/audio/media_kit_position_source.dart';
import '../core/audio/playback_clock.dart';
import '../core/audio/playback_session.dart';
import '../core/audio/queue_order.dart';
import '../core/audio/windows_mci_player.dart';
import '../core/audio/windows_mpv_player.dart';
import '../core/system/android_system_service.dart';
import '../core/system/app_paths.dart';
import '../core/system/app_visibility.dart';
import '../core/system/desktop_lyrics_service.dart';
import '../models/music_models.dart';
import '../models/settings_models.dart';
import 'android_now_playing_bridge.dart';
import 'auth_provider.dart';
import 'local_music_provider.dart';
import 'navigation_provider.dart';
import 'queue_source.dart';
import 'recent_play_provider.dart';
import 'settings_provider.dart';

enum PlayRepeatMode { off, all, one }

class PlayerState {
  final List<SongItem> queue;

  /// Where the songs of the queue came from, by [SongItem.uniqueKey].
  final Map<String, QueueSource> sources;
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
  final String selectedAudioDeviceId;
  final String? selectedAudioDeviceLabel;
  final AudioOutputKind selectedAudioDeviceKind;
  final List<AudioOutputDevice> audioOutputDevices;

  const PlayerState({
    this.queue = const [],
    this.sources = const {},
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
    this.selectedAudioDeviceId = 'auto',
    this.selectedAudioDeviceLabel,
    this.selectedAudioDeviceKind = AudioOutputKind.auto,
    this.audioOutputDevices = const [],
  });

  SongItem? get currentSong =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;

  int get activeLyricIndex => findLyricIndexAt(lyrics, position);

  /// Fast lyric line lookup: O(1) for sequential playback via [hintIndex],
  /// falling back to O(log n) binary search on seeks/jumps.
  static int findLyricIndexAt(
    List<LyricLine> lines,
    Duration pos, {
    int hintIndex = -1,
    int offsetMs = 0,
  }) {
    final len = lines.length;
    if (len == 0) return -1;
    final posMs = max(0, pos.inMilliseconds + offsetMs);

    if (hintIndex >= 0 && hintIndex < len) {
      if (lines[hintIndex].timestamp.inMilliseconds <= posMs) {
        if (hintIndex + 1 >= len ||
            lines[hintIndex + 1].timestamp.inMilliseconds > posMs) {
          return hintIndex;
        }
        if (hintIndex + 2 >= len ||
            lines[hintIndex + 2].timestamp.inMilliseconds > posMs) {
          return hintIndex + 1;
        }
      }
    }

    var lo = 0;
    var hi = len - 1;
    var ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].timestamp.inMilliseconds <= posMs) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// Resolves the live lyric main line, secondary line (translation or next line),
  /// and normalized `[0..1]` progress within the current line for desktop/global lyrics.
  ({String mainLine, String subLine, double lineProgress}) resolveLyricFrame({
    bool twoLineMode = true,
    bool showTranslation = true,
    int timeOffsetMs = 0,
    Duration? positionOverride,
    int? activeIndexOverride,
  }) {
    final song = currentSong;
    if (song == null) {
      return (mainLine: '', subLine: '', lineProgress: 0.0);
    }
    if (isPureMusic) {
      return (
        mainLine: '${song.name} - ${song.artistNames}',
        subLine: '纯音乐，请欣赏',
        lineProgress: 0.0,
      );
    }
    if (lyrics.isEmpty) {
      return (
        mainLine: '${song.name} - ${song.artistNames}',
        subLine: twoLineMode ? '暂无同步歌词' : '',
        lineProgress: 0.0,
      );
    }
    final effectivePos = positionOverride ?? position;
    final posMs = max(0, effectivePos.inMilliseconds + timeOffsetMs);
    final idx = (activeIndexOverride != null && timeOffsetMs == 0)
        ? activeIndexOverride
        : findLyricIndexAt(lyrics, Duration(milliseconds: posMs));
    if (idx < 0 || idx >= lyrics.length) {
      return (
        mainLine: song.name,
        subLine: twoLineMode ? lyrics.first.text : '',
        lineProgress: 0.0,
      );
    }
    final cur = lyrics[idx];
    final next = idx + 1 < lyrics.length ? lyrics[idx + 1] : null;
    final trans = (cur.translation ?? '').trim();
    final subLine = !twoLineMode
        ? ''
        : (showTranslation && trans.isNotEmpty ? trans : (next?.text ?? ''));

    final startMs = cur.timestamp.inMilliseconds;
    final rawEndMs = cur.endTimestamp?.inMilliseconds ??
        (next != null
            ? next.timestamp.inMilliseconds
            : (duration.inMilliseconds > startMs
                ? duration.inMilliseconds
                : startMs + 4500));
    final span = max(400, rawEndMs - startMs);
    final progress = ((posMs - startMs) / span).clamp(0.0, 1.0);
    return (
      mainLine: cur.text,
      subLine: subLine,
      lineProgress: progress,
    );
  }

  PlayerState copyWith({
    List<SongItem>? queue,
    Map<String, QueueSource>? sources,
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
    String? selectedAudioDeviceId,
    String? selectedAudioDeviceLabel,
    bool clearAudioDeviceLabel = false,
    AudioOutputKind? selectedAudioDeviceKind,
    List<AudioOutputDevice>? audioOutputDevices,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      sources: sources ?? this.sources,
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
      selectedAudioDeviceId:
          selectedAudioDeviceId ?? this.selectedAudioDeviceId,
      selectedAudioDeviceLabel: clearAudioDeviceLabel
          ? null
          : (selectedAudioDeviceLabel ?? this.selectedAudioDeviceLabel),
      selectedAudioDeviceKind:
          selectedAudioDeviceKind ?? this.selectedAudioDeviceKind,
      audioOutputDevices: audioOutputDevices ?? this.audioOutputDevices,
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
  DateTime _lastDesktopLyricsSync = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastDesktopPushedIndex = -2;
  int _lastDesktopPushedSongId = -1;

  // Android only: see [_onEnginePosition].
  AndroidNowPlayingBridge? _androidBridge;
  MediaKitPositionSource? _positionSource;
  final PlaybackClock _clock = PlaybackClock();
  Timer? _startupCheckTimer;
  String? _lyricsPendingKey;

  /// Set while the previous track keeps playing until the next one is opened.
  bool _ignoreEnginePosition = false;

  bool _audioFocusDucked = false;

  /// High-frequency progress & active lyric index notifiers decoupled from
  /// [PlayerState] so Android playback ticks do not rebuild Riverpod trees.
  final ValueNotifier<Duration> positionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<int> activeLyricIndexNotifier = ValueNotifier<int>(-1);

  /// Exact position, even while [positionNotifier] is paused in the background.
  Duration get currentPosition =>
      _androidBridge != null ? _clock.position : positionNotifier.value;

  double get _effectivePlayerVolume =>
      state.isMuted ? 0.0 : (state.volume * (_audioFocusDucked ? 0.22 : 1.0));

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
            onAudioFocusDuck: setAudioFocusDucked,
            onBrowse: (list) async => await _androidBridge?.browse(list) ?? [],
            onPlayFromMediaId: playFromMediaId,
            onSetLiked: setCurrentSongLiked,
            onSetLoopMode: setSystemLoopMode,
          );
          AndroidAudioService.instance.setAudioDevicesChangedHandler(
            () => unawaited(refreshAudioOutputDevices()),
          );
          _bindAndroidBackgroundMode();
        }
      }
      _qualityLoaded = _loadSavedQuality();
      unawaited(refreshAudioOutputDevices());
      listenSelf(_keepSession);
      AppVisibility.instance.visible.addListener(_saveOnHide);
      ref.onDispose(() {
        _queueSaveTimer?.cancel();
        _placeSaveTimer?.cancel();
        AppVisibility.instance.visible.removeListener(_saveOnHide);
        for (final sub in _subs) {
          sub.cancel();
        }
        _activeDownloadCancel?.cancel('disposed');
        _startupCheckTimer?.cancel();
        _winMpvPlayer?.dispose();
        _winMciPlayer?.dispose();
        _mediaKitPlayer?.dispose();
        _downloadDio.close();
        positionNotifier.dispose();
        activeLyricIndexNotifier.dispose();
      });
    }
    return const PlayerState();
  }

  // ---------------------------------------------------------------------------
  // Carrying on after the app was closed
  // ---------------------------------------------------------------------------

  Future<void>? _qualityLoaded;
  bool _restoreStarted = false;

  /// Nothing is saved before the last session has been read back.
  bool _sessionReady = false;
  Timer? _queueSaveTimer;
  Timer? _placeSaveTimer;

  /// The current song came back from the last session but is not loaded yet;
  /// it starts here once it is played.
  Duration? _pendingStart;

  /// The song [_pendingStart] belongs to.
  String? _pendingKey;

  /// Brings back the queue that was playing when the app was last closed, and
  /// with [autoPlay] carries on from the same place once the app is in sight.
  Future<void> restoreLastSession({required bool autoPlay}) async {
    if (_restoreStarted) return;
    _restoreStarted = true;
    try {
      await _qualityLoaded;
      final session = await PlaybackSessionStore.load();
      final song = session?.song;
      // Something may have started playing meanwhile.
      if (session == null || song == null || state.queue.isNotEmpty) return;
      _unshuffled = session.shuffled ? session.unshuffled : const [];
      _pendingStart = session.position;
      _pendingKey = song.uniqueKey;
      _clock.sync(session.position);
      positionNotifier.value = session.position;
      state = state.copyWith(
        queue: session.queue,
        sources: session.sources,
        currentIndex: session.index,
        isShuffled: session.shuffled,
        repeatMode: PlayRepeatMode.values.asNameMap()[session.repeatMode] ??
            state.repeatMode,
        position: session.position,
        duration: song.duration,
      );
      if (!song.isLocal && song.hasIdentity) unawaited(_loadLyrics(song));
      if (autoPlay) _playWhenInSight();
    } catch (_) {
    } finally {
      _sessionReady = true;
    }
  }

  void _playWhenInSight() {
    final visible = AppVisibility.instance.visible;
    if (visible.value) {
      unawaited(_startPending());
      return;
    }
    void onChange() {
      if (!visible.value) return;
      visible.removeListener(onChange);
      unawaited(_startPending());
    }

    visible.addListener(onChange);
  }

  /// Loads the restored song, from where it was left. False if there is none.
  Future<bool> _startPending() async {
    final start = _pendingStart;
    final song = state.currentSong;
    if (start == null || song == null) return false;
    // The queue may have changed under it: then a new song starts at the top.
    await playIndexFrom(
      state.currentIndex,
      song.uniqueKey == _pendingKey ? start : Duration.zero,
    );
    return true;
  }

  @visibleForTesting
  Future<void> playIndexFrom(int index, Duration start) =>
      _loadAndPlayIndex(index, start: start);

  void _keepSession(PlayerState? prev, PlayerState next) {
    if (!_sessionReady || prev == null) return;
    if (!identical(prev.queue, next.queue) ||
        !identical(prev.sources, next.sources) ||
        prev.isShuffled != next.isShuffled ||
        prev.repeatMode != next.repeatMode) {
      _queueSaveTimer?.cancel();
      _queueSaveTimer = Timer(
        const Duration(seconds: 1),
        () => unawaited(_saveQueue()),
      );
    }
    if (prev.currentIndex != next.currentIndex ||
        !identical(prev.queue, next.queue)) {
      unawaited(_savePlace());
    }
    if (prev.isPlaying != next.isPlaying) {
      _placeSaveTimer?.cancel();
      if (next.isPlaying) {
        // A kill while playing in the background loses at most this much.
        _placeSaveTimer = Timer.periodic(
          const Duration(seconds: 15),
          (_) => unawaited(_savePlace()),
        );
      } else {
        unawaited(_savePlace());
      }
    }
  }

  void _saveOnHide() {
    if (!AppVisibility.instance.visible.value) unawaited(_savePlace());
  }

  Future<void> _saveQueue() async {
    if (!_sessionReady) return;
    try {
      await PlaybackSessionStore.saveQueue(
        queue: state.queue,
        unshuffled: _unshuffled,
        sources: state.sources,
        shuffled: state.isShuffled,
        repeatMode: state.repeatMode.name,
      );
    } catch (_) {}
  }

  Future<void> _savePlace() async {
    if (!_sessionReady) return;
    try {
      await PlaybackSessionStore.savePlace(
        song: state.currentSong,
        index: state.currentIndex,
        position: _pendingStart ?? currentPosition,
      );
    } catch (_) {}
  }

  /// Writes out what is still waiting, before the app goes away.
  Future<void> _flushSession() async {
    final queuePending = _queueSaveTimer?.isActive ?? false;
    _queueSaveTimer?.cancel();
    await Future.wait([
      if (queuePending) _saveQueue(),
      _savePlace(),
    ]).timeout(const Duration(seconds: 2), onTimeout: () => const []);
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
            final savedDeviceId =
                decoded['audioOutputDeviceId']?.toString().trim();
            state = state.copyWith(preferredQuality: q);
            if (savedDeviceId != null &&
                savedDeviceId.isNotEmpty &&
                _winMpvPlayer != null) {
              final available = _winMpvPlayer!.getAudioOutputDevices();
              if (available.any((d) => d.id == savedDeviceId)) {
                _winMpvPlayer!.setAudioOutputDevice(savedDeviceId);
              }
              await refreshAudioOutputDevices();
            }
          }
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        final q = AudioQuality.fromApiValue(prefs.getString('audioQuality'));
        state = state.copyWith(preferredQuality: q);
      }
    } catch (_) {}
  }

  Future<void> _saveAudioOutputDeviceId(String deviceId) async {
    if (!Platform.isWindows) return;
    try {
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
      map['audioOutputDeviceId'] = deviceId;
      await file.writeAsString(jsonEncode(map));
    } catch (_) {}
  }

  Future<List<AudioOutputDevice>> refreshAudioOutputDevices() async {
    if (Platform.isWindows) {
      if (_winMpvPlayer == null) {
        const fallback = [
          AudioOutputDevice(
            id: 'auto',
            name: '自动（跟随系统默认）',
            kind: AudioOutputKind.auto,
            isActive: true,
          ),
        ];
        state = state.copyWith(
          audioOutputDevices: fallback,
          selectedAudioDeviceId: 'auto',
          selectedAudioDeviceLabel: '自动',
          selectedAudioDeviceKind: AudioOutputKind.auto,
        );
        return fallback;
      }
      final list = _winMpvPlayer!.getAudioOutputDevices();
      final active = list.firstWhere(
        (d) => d.isActive,
        orElse: () => list.isNotEmpty
            ? list.first
            : const AudioOutputDevice(
                id: 'auto',
                name: '自动（跟随系统默认）',
                kind: AudioOutputKind.auto,
                isActive: true,
              ),
      );
      state = state.copyWith(
        audioOutputDevices: list,
        selectedAudioDeviceId: active.id,
        selectedAudioDeviceLabel:
            active.id == 'auto' ? '自动' : active.kind.shortLabel,
        selectedAudioDeviceKind: active.kind,
      );
      return list;
    }

    if (Platform.isAndroid) {
      final list = await AndroidAudioService.instance.getAudioOutputDevices();
      if (list.isEmpty) return state.audioOutputDevices;
      final connectedActive = list.where((d) => d.isConnected && d.isActive);
      final picked = connectedActive.isNotEmpty
          ? connectedActive.first
          : list.firstWhere(
              (d) => d.kind != AudioOutputKind.auto && d.isConnected,
              orElse: () => list.first,
            );
      final externalConnected = list.firstWhere(
        (d) =>
            d.isConnected &&
            (d.kind == AudioOutputKind.bluetooth ||
                d.kind == AudioOutputKind.headphone),
        orElse: () => picked,
      );
      final effectiveKind = picked.kind == AudioOutputKind.auto
          ? (externalConnected.kind != AudioOutputKind.auto
              ? externalConnected.kind
              : AudioOutputKind.speaker)
          : picked.kind;
      state = state.copyWith(
        audioOutputDevices: list,
        selectedAudioDeviceId: picked.id,
        selectedAudioDeviceLabel: effectiveKind.shortLabel,
        selectedAudioDeviceKind: effectiveKind,
      );
      return list;
    }
    return const [];
  }

  Future<String?> setAudioOutputDevice(AudioOutputDevice device) async {
    if (Platform.isWindows) {
      if (_winMpvPlayer == null) {
        return '当前播放器后端不支持切换输出设备';
      }
      _winMpvPlayer!.setAudioOutputDevice(device.id);
      await _saveAudioOutputDeviceId(device.id);
      await refreshAudioOutputDevices();
      return '已切换播放渠道：${device.name}';
    }

    if (Platform.isAndroid) {
      if (!device.isConnected) {
        return '未检测到已连接的有线或蓝牙耳机';
      }
      final res =
          await AndroidAudioService.instance.setAudioOutputRoute(device.id);
      await refreshAudioOutputDevices();
      return switch (res) {
        'auto' => '播放渠道已设为跟随系统自动切换',
        'already_speaker' => '当前正通过手机扬声器外放',
        'no_headphone' => '未检测到已连接的有线或蓝牙耳机',
        'opened_switcher' => '已唤起系统音频输出面板，可在面板中切换手机与耳机',
        _ => '已刷新当前音频输出状态',
      };
    }
    return null;
  }

  Future<void> openSystemAudioOutputSwitcher() async {
    if (Platform.isAndroid) {
      await AndroidAudioService.instance.openMediaOutputSwitcher();
    }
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
        pushLyricsSnapshot();
      }),
    );
    _subs.add(
      wp.onPositionChanged.listen((pos) {
        _syncProgressTrackers(pos);
        state = state.copyWith(position: pos);
        _onPositionTickForLyrics();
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
        handleTrackCompleted();
      }),
    );
  }

  void _bindWindowsMciStreams() {
    final wp = _winMciPlayer!;
    _subs.add(
      wp.onPlayingChanged.listen((playing) {
        state = state.copyWith(isPlaying: playing, isBuffering: false);
        pushLyricsSnapshot();
      }),
    );
    _subs.add(
      wp.onPositionChanged.listen((pos) {
        _syncProgressTrackers(pos);
        state = state.copyWith(position: pos);
        _onPositionTickForLyrics();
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
        handleTrackCompleted();
      }),
    );
  }

  void _syncProgressTrackers(Duration pos) {
    positionNotifier.value = pos;
    _updateLyricIndex(pos);
  }

  void _updateLyricIndex(Duration pos) {
    final nextIdx = PlayerState.findLyricIndexAt(
      state.lyrics,
      pos,
      hintIndex: activeLyricIndexNotifier.value,
    );
    if (nextIdx != activeLyricIndexNotifier.value) {
      activeLyricIndexNotifier.value = nextIdx;
    }
  }

  void _onPositionTickForLyrics() {
    final settings = ref.read(settingsProvider);
    final cfg = settings.desktopLyrics;
    if (!cfg.enabled) return;
    final songId = state.currentSong?.id ?? 0;
    final effectiveIdx = cfg.timeOffsetMs == 0
        ? activeLyricIndexNotifier.value
        : PlayerState.findLyricIndexAt(
            state.lyrics,
            positionNotifier.value,
            offsetMs: cfg.timeOffsetMs,
          );
    final lineChanged =
        effectiveIdx != _lastDesktopPushedIndex ||
        songId != _lastDesktopPushedSongId;
    final now = DateTime.now();
    if (!lineChanged &&
        now.difference(_lastDesktopLyricsSync).inMilliseconds < 50) {
      return;
    }
    _lastDesktopLyricsSync = now;
    _lastDesktopPushedIndex = effectiveIdx;
    _lastDesktopPushedSongId = songId;
    _pushDesktopLyricsNow(cfg);
  }

  void pushLyricsSnapshot() {
    if (_androidBridge case final bridge?) {
      // The native service draws the floating lyrics from the same data.
      bridge.requestSync(positionChanged: true);
      return;
    }
    final settings = ref.read(settingsProvider);
    final cfg = settings.desktopLyrics;
    if (cfg.enabled) {
      _lastDesktopLyricsSync = DateTime.now();
      _lastDesktopPushedSongId = state.currentSong?.id ?? 0;
      _lastDesktopPushedIndex = cfg.timeOffsetMs == 0
          ? activeLyricIndexNotifier.value
          : PlayerState.findLyricIndexAt(
              state.lyrics,
              positionNotifier.value,
              offsetMs: cfg.timeOffsetMs,
            );
      _pushDesktopLyricsNow(cfg);
    }
  }

  void _pushDesktopLyricsNow(DesktopLyricsConfig cfg) {
    final song = state.currentSong;
    if (song == null) {
      unawaited(
        DesktopLyricsService.instance.updateLyricState(
          mainLine: 'Lumen Music',
          subLine: cfg.twoLineMode ? '等待播放歌曲' : '',
          songTitle: 'Lumen Music',
          artist: '',
          isPlaying: false,
          lineProgress: 0.0,
          songId: 0,
        ),
      );
      return;
    }
    final frame = state.resolveLyricFrame(
      twoLineMode: cfg.twoLineMode,
      showTranslation: cfg.showTranslation,
      timeOffsetMs: cfg.timeOffsetMs,
      positionOverride: positionNotifier.value,
      activeIndexOverride: activeLyricIndexNotifier.value,
    );
    unawaited(
      DesktopLyricsService.instance.updateLyricState(
        mainLine: frame.mainLine,
        subLine: frame.subLine,
        songTitle: song.name,
        artist: song.artistNames,
        isPlaying: state.isPlaying,
        lineProgress: cfg.karaokeHighlight ? frame.lineProgress : 1.0,
        songId: song.id,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Android background mode
  // ---------------------------------------------------------------------------

  void _bindAndroidBackgroundMode() {
    _positionSource = MediaKitPositionSource(_mediaKitPlayer!);
    final bridge = _androidBridge = AndroidNowPlayingBridge(
      ref,
      readState: () => state,
      readPosition: () => _clock.position,
      lyricsPending: () =>
          _lyricsPendingKey != null &&
          _lyricsPendingKey == state.currentSong?.uniqueKey,
    )..init();
    listenSelf((_, next) {
      _clock.setRunning(next.isPlaying && !next.isBuffering);
      bridge.requestSync();
    });
    final visible = AppVisibility.instance.visible;
    visible.addListener(_onVisibilityChanged);
    ref.onDispose(() => visible.removeListener(_onVisibilityChanged));
  }

  bool get _isHidden =>
      _androidBridge != null && !AppVisibility.instance.visible.value;

  void _onVisibilityChanged() {
    final visible = AppVisibility.instance.visible.value;
    unawaited(_positionSource?.setObserved(visible));
    if (!visible) return;
    // Show the right place at once; the engine's next report refines it.
    _syncProgressTrackers(_clock.position);
  }

  /// Handles the engine's position reports on Android. They arrive far more
  /// often than the UI can show, and not at all while the app is hidden.
  void _onEnginePosition(Duration pos) {
    if (_ignoreEnginePosition) return;
    _clock.sync(pos);
    _androidBridge?.checkDrift(pos);
    if (_isHidden) return;
    final shown = positionNotifier.value;
    if (pos >= shown && pos - shown < const Duration(milliseconds: 200)) {
      _updateLyricIndex(pos);
      return;
    }
    _syncProgressTrackers(pos);
  }

  /// Without position reports the clock has to be corrected at the moments
  /// where it may be off: after buffering and shortly after a track starts.
  Future<void> _resyncHiddenPosition() async {
    if (!_isHidden || _ignoreEnginePosition) return;
    final requestId = _playRequestId;
    final pos = await _positionSource?.read();
    if (pos == null || requestId != _playRequestId) return;
    if (state.isBuffering && _mediaKitPlayer?.state.buffering == false) {
      state = state.copyWith(isBuffering: false);
    }
    _clock.sync(pos);
    _androidBridge?.checkDrift(pos);
  }

  Future<void> playFromMediaId(String mediaId) async {
    final found = _androidBridge?.locate(mediaId);
    if (found == null) return;
    if (identical(found.songs, state.queue)) {
      await jumpToIndex(found.index);
    } else {
      await _startQueue(found.songs, found.index, null);
    }
  }

  Future<void> setCurrentSongLiked(bool liked) async {
    final song = state.currentSong;
    if (song == null) return;
    final session = ref.read(authProvider).sessionFor(song.platform);
    if (session == null || session.containsLikedSong(song) == liked) return;
    await ref.read(authProvider.notifier).toggleLikeSong(song);
  }

  void setSystemLoopMode(int code) {
    final mode = SystemLoopMode.fromCode(code);
    if (mode == null) return;
    _setShuffled(mode == SystemLoopMode.shuffle);
    state = state.copyWith(
      repeatMode: mode == SystemLoopMode.single
          ? PlayRepeatMode.one
          : PlayRepeatMode.all,
    );
  }

  void _bindMediaKitStreams() {
    final mp = _mediaKitPlayer!;
    _subs.add(
      mp.stream.playing.listen((playing) {
        state = state.copyWith(isPlaying: playing);
        pushLyricsSnapshot();
      }),
    );
    _subs.add(
      mp.stream.buffering.listen((buffering) {
        state = state.copyWith(isBuffering: buffering);
        if (!buffering) unawaited(_resyncHiddenPosition());
      }),
    );
    _subs.add(
      mp.stream.position.listen((pos) {
        if (_androidBridge != null) {
          _onEnginePosition(pos);
          return;
        }
        _syncProgressTrackers(pos);
        state = state.copyWith(position: pos);
        _onPositionTickForLyrics();
      }),
    );
    _subs.add(
      mp.stream.duration.listen((dur) {
        if (dur > Duration.zero) {
          state = state.copyWith(duration: dur);
        }
      }),
    );
    _subs.add(
      mp.stream.completed.listen((completed) {
        if (completed) {
          handleTrackCompleted();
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

  /// The songs come from the open page unless [source] says otherwise.
  Future<void> playQueue(
    List<SongItem> songs, {
    int initialIndex = 0,
    QueueSource? source,
  }) =>
      _startQueue(
        songs,
        initialIndex,
        source ?? QueueSource.ofPage(ref.read(navigationProvider)),
      );

  Future<void> _startQueue(
    List<SongItem> songs,
    int initialIndex,
    QueueSource? source,
  ) async {
    if (songs.isEmpty) return;
    var order = (
      songs: List<SongItem>.from(songs),
      current: initialIndex.clamp(0, songs.length - 1),
    );
    if (state.isShuffled) {
      _unshuffled = order.songs;
      order = shuffleQueue(order.songs, order.current);
    }
    state = state.copyWith(
      queue: order.songs,
      sources: source == null
          ? const {}
          : {for (final song in songs) song.uniqueKey: source},
      currentIndex: order.current,
      clearError: true,
    );
    await _loadAndPlayIndex(order.current);
  }

  /// The order to return to when shuffling ends.
  List<SongItem> _unshuffled = const [];

  /// Shuffling rearranges the queue itself, so that the list shows what comes
  /// next and "play next" works as usual.
  void _setShuffled(bool shuffled) {
    if (shuffled == state.isShuffled) return;
    final queue = state.queue;
    final QueueOrder order;
    if (shuffled) {
      _unshuffled = queue;
      order = shuffleQueue(queue, state.currentIndex);
    } else {
      order = restoreQueue(_unshuffled, queue, state.currentIndex);
      _unshuffled = const [];
    }
    state = state.copyWith(
      isShuffled: shuffled,
      queue: order.songs,
      currentIndex: order.current,
    );
  }

  /// Takes a song out of the queue. The current one stays.
  void removeFromQueue(int index) {
    final current = state.currentIndex;
    if (index == current || index < 0 || index >= state.queue.length) return;
    state = state.copyWith(
      queue: [...state.queue]..removeAt(index),
      currentIndex: index < current ? current - 1 : current,
    );
  }

  /// Empties the queue. What is playing goes on to its end.
  void clearQueue() {
    final song = state.currentSong;
    _unshuffled = const [];
    state = state.copyWith(
      queue: [?song],
      currentIndex: song == null ? -1 : 0,
    );
  }

  /// [to] is the position after the song has been taken out.
  void moveQueueItem(int from, int to) {
    final length = state.queue.length;
    if (from == to || from < 0 || from >= length || to < 0 || to >= length) {
      return;
    }
    final order = moveInQueue(
      (songs: state.queue, current: state.currentIndex),
      from,
      to,
    );
    state = state.copyWith(queue: order.songs, currentIndex: order.current);
  }

  /// [PlayerState.sources] with a song that is added from the open page.
  Map<String, QueueSource> _sourcesWith(SongItem song) {
    final source = QueueSource.ofPage(ref.read(navigationProvider));
    return source == null || state.sources.containsKey(song.uniqueKey)
        ? state.sources
        : {...state.sources, song.uniqueKey: source};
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
    state = state.copyWith(
      queue: nextQueue,
      sources: _sourcesWith(song),
      currentIndex: insertIdx,
    );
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
    state = state.copyWith(
      queue: nextQueue,
      sources: _sourcesWith(song),
      currentIndex: curIdx,
    );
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
    state = state.copyWith(queue: nextQueue, sources: _sourcesWith(song));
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
    await _flushSession();
    _disposedForExit = true;
    ++_playRequestId;
    _activeDownloadCancel?.cancel('app_exit');
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    unawaited(DesktopLyricsService.instance.destroy());
    _winMpvPlayer?.dispose();
    _winMpvPlayer = null;
    _winMciPlayer?.dispose();
    _winMciPlayer = null;
    await _mediaKitPlayer?.dispose();
    _mediaKitPlayer = null;
    state = state.copyWith(isPlaying: false, isBuffering: false);
  }

  Future<void> _playLocalFile(
    String filePath, {
    Duration start = Duration.zero,
  }) async {
    if (_disposedForExit) return;
    if (_winMpvPlayer != null) {
      await _winMpvPlayer!.playFile(filePath);
      _winMpvPlayer!.setVolume(state.isMuted ? 0 : state.volume);
      if (start > Duration.zero) _winMpvPlayer!.seek(start);
    } else if (_winMciPlayer != null) {
      await _winMciPlayer!.playFile(filePath);
      _winMciPlayer!.setVolume(state.isMuted ? 0 : state.volume);
      if (start > Duration.zero) _winMciPlayer!.seek(start);
    } else {
      await _mediaKitPlayer!.open(
        Media(filePath, start: start > Duration.zero ? start : null),
        play: true,
      );
      await _mediaKitPlayer!.setVolume(_effectivePlayerVolume * 100);
    }
  }

  /// Recommendations mix in songs that need a subscription, so a few in a row
  /// must not stop the music. Beyond that the account or network is at fault.
  static const int _maxSkippedInRow = 6;

  Future<void> _loadAndPlayIndex(
    int index, {
    int skipFailures = 0,
    Duration start = Duration.zero,
  }) async {
    if (_disposedForExit || index < 0 || index >= state.queue.length) return;
    _pendingStart = null;
    final reqId = ++_playRequestId;
    _activeDownloadCancel?.cancel('superseded');
    final cancelToken = CancelToken();
    _activeDownloadCancel = cancelToken;

    if (Platform.isAndroid) {
      unawaited(AndroidAudioService.instance.requestAudioFocus());
    }

    _ignoreEnginePosition = true;
    _clock.sync(start);
    positionNotifier.value = start;
    activeLyricIndexNotifier.value = -1;

    final song = state.queue[index];
    final needsLyrics = !song.isLocal && song.hasIdentity;
    _lyricsPendingKey = needsLyrics ? song.uniqueKey : null;
    state = state.copyWith(
      currentIndex: index,
      position: start,
      duration: song.duration,
      isBuffering: true,
      loadingStatus: '正在加载...',
      clearQualityLabel: true,
      lyrics: const [],
      isPureMusic: false,
      clearError: true,
    );

    if (needsLyrics) unawaited(_loadLyrics(song));
    pushLyricsSnapshot();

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
        await _playLocalFile(song.localPath!, start: start);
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
        await _playLocalFile(downloadedPath, start: start);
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
            skipFailures < _maxSkippedInRow &&
            skipFailures + 1 < state.queue.length) {
          // Not [index]: the queue may have been rearranged meanwhile.
          final nextIdx = (state.currentIndex + 1) % state.queue.length;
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
        } else {
          unawaited(AppPaths.touchCacheFile(localFile));
        }
        if (reqId != _playRequestId) return;
        final maxCacheBytes = ref.read(settingsProvider).audioCacheMaxBytes;
        unawaited(
          AppPaths.pruneAudioCacheLru(
            maxBytes: maxCacheBytes,
            excludePath: localFile.path,
          ),
        );
        state = state.copyWith(clearLoadingStatus: true);
        await _playLocalFile(localFile.path, start: start);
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
            unawaited(AppPaths.touchCacheFile(cachedFile));
            final maxCacheBytes = ref.read(settingsProvider).audioCacheMaxBytes;
            unawaited(
              AppPaths.pruneAudioCacheLru(
                maxBytes: maxCacheBytes,
                excludePath: cachedFile.path,
              ),
            );
            state = state.copyWith(clearLoadingStatus: true);
            await _playLocalFile(cachedFile.path, start: start);
            ref.recordSongPlayed(song);
            return;
          }
        }
        state = state.copyWith(clearLoadingStatus: true);
        await _mediaKitPlayer!.open(
          Media(
            info.url,
            httpHeaders: streamHeaders,
            start: start > Duration.zero ? start : null,
          ),
          play: true,
        );
        await _mediaKitPlayer!.setVolume(_effectivePlayerVolume * 100);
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
    } finally {
      if (reqId == _playRequestId) {
        _ignoreEnginePosition = false;
        if (_androidBridge != null) {
          _startupCheckTimer?.cancel();
          _startupCheckTimer = Timer(
            const Duration(milliseconds: 1500),
            () => unawaited(_resyncHiddenPosition()),
          );
        }
      }
    }
  }

  Future<void> _loadLyrics(SongItem song) async {
    try {
      final res = await _platformService.getLyric(song);
      if (state.currentSong?.uniqueKey == song.uniqueKey) {
        activeLyricIndexNotifier.value = PlayerState.findLyricIndexAt(
          res.lines,
          currentPosition,
        );
        state = state.copyWith(
          lyrics: res.lines,
          isPureMusic: res.isPureMusic,
        );
        pushLyricsSnapshot();
      }
    } catch (_) {
    } finally {
      if (_lyricsPendingKey == song.uniqueKey) {
        _lyricsPendingKey = null;
        _androidBridge?.requestSync();
      }
    }
  }

  /// Set by the sleep timer: the song that is playing is the last one.
  bool _stopAtTrackEnd = false;

  /// Stops when the current song ends instead of going on to the next one.
  void setStopAtTrackEnd(bool enabled) => _stopAtTrackEnd = enabled;

  @visibleForTesting
  void handleTrackCompleted() {
    if (_stopAtTrackEnd) {
      // Stay on this song, ready to start over, so the queue does not move on.
      _stopAtTrackEnd = false;
      unawaited(pausePlayback().then((_) => seek(Duration.zero)));
      state = state.copyWith(completedCount: state.completedCount + 1);
      return;
    }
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
    if (await _startPending()) return;
    if (Platform.isAndroid) {
      unawaited(AndroidAudioService.instance.requestAudioFocus());
    }
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.resume();
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.resume();
    } else {
      await _mediaKitPlayer?.play();
    }
  }

  Future<void> setAudioFocusDucked(bool ducked) async {
    if (_audioFocusDucked == ducked) return;
    _audioFocusDucked = ducked;
    if (_mediaKitPlayer != null) {
      await _mediaKitPlayer!.setVolume(_effectivePlayerVolume * 100);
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
    if (!state.isPlaying && await _startPending()) return;
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.togglePlayPause();
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.togglePlayPause();
    } else {
      if (!state.isPlaying && Platform.isAndroid) {
        unawaited(AndroidAudioService.instance.requestAudioFocus());
      }
      await _mediaKitPlayer?.playOrPause();
    }
  }

  Future<void> seek(Duration position) async {
    if (_pendingStart != null) {
      // Not loaded yet: it will start from here.
      _pendingStart = position;
      _pendingKey = state.currentSong?.uniqueKey;
      _clock.sync(position);
      positionNotifier.value = position;
      state = state.copyWith(position: position);
      unawaited(_savePlace());
      return;
    }
    _clock.sync(position);
    _syncProgressTrackers(position);
    if (!Platform.isAndroid) {
      state = state.copyWith(position: position);
    }
    pushLyricsSnapshot();
    if (_winMpvPlayer != null) {
      _winMpvPlayer!.seek(position);
    } else if (_winMciPlayer != null) {
      _winMciPlayer!.seek(position);
    } else {
      await _mediaKitPlayer?.seek(position);
    }
    _syncProgressTrackers(position);
    if (!Platform.isAndroid) {
      state = state.copyWith(position: position);
    }
    pushLyricsSnapshot();
    unawaited(_savePlace());
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    int nextIndex;
    if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == PlayRepeatMode.all ||
        (state.isShuffled && state.queue.length > 1)) {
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
    if (currentPosition.inSeconds > 4) {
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
      await _mediaKitPlayer?.setVolume(
        (clamped * (_audioFocusDucked ? 0.22 : 1.0)) * 100,
      );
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
        await _mediaKitPlayer?.setVolume(
          (restored * (_audioFocusDucked ? 0.22 : 1.0)) * 100,
        );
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

  void toggleShuffle() => _setShuffled(!state.isShuffled);

  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      PlayRepeatMode.off => PlayRepeatMode.all,
      PlayRepeatMode.all => PlayRepeatMode.one,
      PlayRepeatMode.one => PlayRepeatMode.off,
    };
    state = state.copyWith(repeatMode: nextMode);
  }

  /// One button for both settings: the whole list, one song, random order.
  void cyclePlayMode() {
    if (state.isShuffled) {
      _setShuffled(false);
      state = state.copyWith(repeatMode: PlayRepeatMode.all);
    } else if (state.repeatMode == PlayRepeatMode.one) {
      state = state.copyWith(repeatMode: PlayRepeatMode.all);
      _setShuffled(true);
    } else {
      state = state.copyWith(
        repeatMode: state.repeatMode == PlayRepeatMode.all
            ? PlayRepeatMode.one
            : PlayRepeatMode.all,
      );
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);
