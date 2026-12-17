import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/music_platform_service.dart';
import '../core/audio/playback_clock.dart';
import '../core/system/android_system_service.dart';
import '../core/system/artwork_disk_cache.dart';
import '../models/music_models.dart';
import '../models/settings_models.dart';
import '../ui/widgets/album_art.dart';
import 'auth_provider.dart';
import 'local_music_provider.dart';
import 'player_provider.dart';
import 'settings_provider.dart';

/// Loop modes as the system media card understands them.
enum SystemLoopMode {
  list(1),
  single(2),
  shuffle(3);

  final int code;
  const SystemLoopMode(this.code);

  static SystemLoopMode? fromCode(int? code) {
    for (final mode in values) {
      if (mode.code == code) return mode;
    }
    return null;
  }

  static SystemLoopMode of(PlayerState state) {
    if (state.isShuffled) return shuffle;
    return state.repeatMode == PlayRepeatMode.one ? single : list;
  }
}

/// Lyrics as parallel arrays, which the platform codec copies without boxing.
Map<String, Object?> encodeLyricTimeline(List<LyricLine> lines) => {
      'starts': Int32List.fromList(
        [for (final l in lines) l.timestamp.inMilliseconds],
      ),
      'ends': Int32List.fromList(
        [for (final l in lines) l.endTimestamp?.inMilliseconds ?? -1],
      ),
      'texts': [for (final l in lines) l.text],
      'translations': [for (final l in lines) (l.translation ?? '').trim()],
    };

/// Keeps the native media service in step with the player.
///
/// The service receives the whole lyric timeline once per song and advances it
/// on its own, so nothing here has to run periodically while music plays.
class AndroidNowPlayingBridge {
  AndroidNowPlayingBridge(
    this._ref, {
    required PlayerState Function() readState,
    required Duration Function() readPosition,
    required bool Function() lyricsPending,
  })  : _readState = readState,
        _readPosition = readPosition,
        _lyricsPending = lyricsPending;

  static const String favoriteList = 'favorite';
  static const String localList = 'local';
  static const int _maxBrowseItems = 200;

  final Ref _ref;
  final PlayerState Function() _readState;
  final Duration Function() _readPosition;
  final bool Function() _lyricsPending;

  bool _scheduled = false;
  bool _positionDirty = false;
  Map<String, Object?> _lastFields = const {};

  /// Mirrors what the native side currently believes the position to be.
  final PlaybackClock _nativeClock = PlaybackClock();
  final Stopwatch _sinceDriftFix = Stopwatch()..start();

  List<LyricLine>? _sentLyrics;
  String? _sentLyricsKey;
  int _lyricsRevision = 0;

  List<SongItem>? _lastQueue;
  int _queueRevision = 0;
  int _favoriteRevision = 0;
  int _localRevision = 0;

  String? _coverKey;
  String? _coverPath;

  ({int revision, List<SongItem> songs})? _favorites;

  void init() {
    _ref.listen(
      authProvider.select((a) => a.sessions),
      (_, _) {
        _favoriteRevision++;
        requestSync();
      },
    );
    _ref.listen(
      localMusicProvider.select((s) => (s.scannedTracks, s.downloadedTracks)),
      (_, _) {
        _localRevision++;
        requestSync();
      },
    );
  }

  /// Coalesces the bursts of state changes a track switch produces.
  void requestSync({bool positionChanged = false}) {
    _positionDirty |= positionChanged;
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_sync);
  }

  /// Called with every engine report while the app is visible.
  void checkDrift(Duration enginePosition) {
    final drift =
        (enginePosition - _nativeClock.position).inMilliseconds.abs();
    if (drift < 300 || _sinceDriftFix.elapsedMilliseconds < 1000) return;
    _sinceDriftFix.reset();
    requestSync(positionChanged: true);
  }

  void _sync() {
    _scheduled = false;
    final state = _readState();
    final song = state.currentSong;
    if (song == null) return;

    if (!identical(_lastQueue, state.queue)) {
      _lastQueue = state.queue;
      _queueRevision++;
    }
    _prepareCover(song);

    final settings = _ref.read(settingsProvider);
    final fields = _describe(state, song, settings);
    final lyricsChanged = !identical(_sentLyrics, state.lyrics) ||
        _sentLyricsKey != song.uniqueKey;
    if (!_positionDirty && !lyricsChanged && mapEquals(fields, _lastFields)) {
      return;
    }
    _positionDirty = false;
    _lastFields = fields;
    if (lyricsChanged) {
      _sentLyrics = state.lyrics;
      _sentLyricsKey = song.uniqueKey;
      _lyricsRevision++;
    }

    final position = _readPosition();
    _nativeClock
      ..sync(position)
      ..setRunning(state.isPlaying && !state.isBuffering);
    unawaited(
      AndroidAudioService.instance.updateNowPlaying({
        ...fields,
        'positionMs': position.inMilliseconds,
        'lyricsRevision': _lyricsRevision,
        if (lyricsChanged) 'lyrics': encodeLyricTimeline(state.lyrics),
      }),
    );
  }

  Map<String, Object?> _describe(
    PlayerState state,
    SongItem song,
    SettingsState settings,
  ) {
    final desktop = settings.desktopLyrics;
    return {
      'mediaId': song.uniqueKey,
      'title': song.name,
      'artist': song.artistNames,
      'album': song.album.name,
      'coverUrl': _artworkUrl(song).primary,
      'coverPath': _coverKey == song.uniqueKey ? _coverPath : null,
      'isPlaying': state.isPlaying,
      'isBuffering': state.isBuffering,
      'durationMs': state.duration.inMilliseconds,
      'isPureMusic': state.isPureMusic,
      'lyricsPending': _lyricsPending(),
      'liked': _likedState(song),
      'loopMode': SystemLoopMode.of(state).code,
      'queueRevision': _queueRevision,
      'favoriteRevision': _favoriteRevision,
      'localRevision': _localRevision,
      'globalLyricsEnabled': settings.enableGlobalStatusBarLyrics,
      'lyricsInTitle': settings.globalStatusLyricMode ==
          GlobalStatusLyricMode.titlePriority,
      'desktopLyricsEnabled': desktop.enabled,
      'desktopLyricsLocked': desktop.enabled && desktop.locked,
      'notificationControls': settings.notificationControls,
    };
  }

  /// `null` when the song cannot be liked (local file or not logged in).
  bool? _likedState(SongItem song) {
    if (song.isLocal || !song.hasIdentity) return null;
    return _ref
        .read(authProvider)
        .sessionFor(song.platform)
        ?.containsLikedSong(song);
  }

  static ({String primary, String? fallback}) _artworkUrl(SongItem song) =>
      NeteaseNetworkImage.resolveArtworkUrl(song.coverUrl, targetPx: 480);

  void _prepareCover(SongItem song) {
    final key = song.uniqueKey;
    if (_coverKey == key) return;
    _coverKey = key;
    _coverPath = null;
    final art = _artworkUrl(song);
    if (art.primary.isEmpty) return;
    unawaited(() async {
      final path = await ArtworkDiskCache.instance.ensureFile(
        art.primary,
        () => NeteaseNetworkImage.fetchImageBytes(
          art.primary,
          fallbackUrl: art.fallback,
        ),
      );
      if (path == null || _coverKey != key) return;
      _coverPath = path;
      requestSync();
    }());
  }

  // ---------------------------------------------------------------------------
  // Browsing from the system media card
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> browse(String list) async {
    final songs = switch (list) {
      favoriteList => await _loadFavorites(),
      localList => _localSongs(),
      _ => _queueWindow(_readState()),
    };
    return [
      for (final song in songs.take(_maxBrowseItems))
        {
          'mediaId': song.uniqueKey,
          'title': song.name,
          'artist': song.artistNames,
          'album': song.album.name,
          'coverUrl': NeteaseNetworkImage.resolveArtworkUrl(
            song.coverUrl,
            targetPx: 120,
          ).primary,
          'durationMs': song.duration.inMilliseconds,
        },
    ];
  }

  /// Part of a long queue that always contains the current song.
  static List<SongItem> _queueWindow(PlayerState state) {
    final queue = state.queue;
    if (queue.length <= _maxBrowseItems) return queue;
    final start = (state.currentIndex - _maxBrowseItems ~/ 4)
        .clamp(0, queue.length - _maxBrowseItems);
    return queue.sublist(start, start + _maxBrowseItems);
  }

  List<SongItem> _localSongs() {
    final local = _ref.read(localMusicProvider);
    final seen = <String>{};
    return [
      for (final song in [
        for (final d in local.downloadedTracks) d.song,
        ...local.scannedTracks,
      ])
        if (seen.add(song.uniqueKey)) song,
    ];
  }

  Future<List<SongItem>> _loadFavorites() async {
    final cached = _favorites;
    if (cached != null && cached.revision == _favoriteRevision) {
      return cached.songs;
    }
    final auth = _ref.read(authProvider);
    final current = _readState().currentSong?.platform;
    final session = (current == null ? null : auth.sessionFor(current)) ??
        auth.sessions.values.firstOrNull;
    final playlist = session?.favoritePlaylist;
    if (playlist == null) return const [];
    final revision = _favoriteRevision;
    try {
      final detail = await MusicPlatformService.instance
          .getPlaylistDetail(playlist.toTarget());
      _favorites = (revision: revision, songs: detail.tracks);
      return detail.tracks;
    } catch (_) {
      return cached?.songs ?? const [];
    }
  }

  /// Finds a song offered by [browse] together with the list it came from.
  ({List<SongItem> songs, int index})? locate(String mediaId) {
    for (final songs in [
      _readState().queue,
      _favorites?.songs ?? const <SongItem>[],
      _localSongs(),
    ]) {
      final index = songs.indexWhere((s) => s.uniqueKey == mediaId);
      if (index >= 0) return (songs: songs, index: index);
    }
    return null;
  }
}
