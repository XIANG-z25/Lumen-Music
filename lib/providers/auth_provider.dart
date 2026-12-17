import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/kugou_client.dart';
import '../core/api/music_platform_service.dart';
import '../core/api/netease_client.dart';
import '../core/api/qq_music_client.dart';
import '../core/library/song_batch.dart';
import '../models/music_models.dart';
import 'settings_provider.dart';

class PlatformAccountSession {
  final MusicPlatform platform;
  final UserProfile user;
  final List<PlaylistItem> playlists;
  final List<AlbumItem> subscribedAlbums;
  final Set<String> likedSongKeys;

  const PlatformAccountSession({
    required this.platform,
    required this.user,
    this.playlists = const [],
    this.subscribedAlbums = const [],
    this.likedSongKeys = const {},
  });

  List<PlaylistItem> get createdPlaylists => playlists
      .where((p) =>
          !p.isSubscribed &&
          (p.creatorUserId == 0 || p.creatorUserId == user.userId))
      .toList();

  List<PlaylistItem> get subscribedPlaylists => playlists
      .where((p) =>
          p.isSubscribed ||
          (p.creatorUserId != 0 && p.creatorUserId != user.userId))
      .toList();

  PlaylistItem? get favoritePlaylist {
    for (final p in createdPlaylists) {
      if (p.isLikedPlaylist ||
          (platform == MusicPlatform.netease && p.specialType == 5) ||
          (platform == MusicPlatform.qq && p.dirId == 201)) {
        return p;
      }
    }
    return createdPlaylists.isNotEmpty
        ? createdPlaylists.first
        : (playlists.isNotEmpty ? playlists.first : null);
  }

  bool containsLikedSong(SongItem song) {
    if (song.platform != platform) return false;
    if (likedSongKeys.contains(song.uniqueKey)) return true;
    if (song.id > 0 && likedSongKeys.contains('${platform.code}_id:${song.id}')) {
      return true;
    }
    return false;
  }

  PlatformAccountSession copyWith({
    UserProfile? user,
    List<PlaylistItem>? playlists,
    List<AlbumItem>? subscribedAlbums,
    Set<String>? likedSongKeys,
  }) {
    return PlatformAccountSession(
      platform: platform,
      user: user ?? this.user,
      playlists: playlists ?? this.playlists,
      subscribedAlbums: subscribedAlbums ?? this.subscribedAlbums,
      likedSongKeys: likedSongKeys ?? this.likedSongKeys,
    );
  }
}

class AuthState {
  final Map<MusicPlatform, PlatformAccountSession> sessions;
  final Map<String, int> playlistVersions;
  final bool isLoading;
  final String? error;

  const AuthState({
    this.sessions = const {},
    this.playlistVersions = const {},
    this.isLoading = false,
    this.error,
  });

  bool get isLoggedIn => sessions.isNotEmpty;

  bool isPlatformLoggedIn(MusicPlatform platform) =>
      sessions.containsKey(platform);

  List<MusicPlatform> get loggedInPlatforms =>
      MusicPlatform.values.where(isPlatformLoggedIn).toList();

  PlatformAccountSession? sessionFor(MusicPlatform platform) =>
      sessions[platform];

  UserProfile? profileFor(MusicPlatform platform) => sessions[platform]?.user;

  // Legacy convenience accessors (default to NetEase if present, else first session)
  PlatformAccountSession? get _primarySession =>
      sessions[MusicPlatform.netease] ??
      (sessions.isNotEmpty ? sessions.values.first : null);

  UserProfile? get user => _primarySession?.user;

  List<PlaylistItem> get playlists =>
      sessions[MusicPlatform.netease]?.playlists ??
      _primarySession?.playlists ??
      const [];

  List<AlbumItem> get subscribedAlbums =>
      sessions[MusicPlatform.netease]?.subscribedAlbums ??
      _primarySession?.subscribedAlbums ??
      const [];

  Set<int> get likedSongIds {
    final ne = sessions[MusicPlatform.netease];
    if (ne == null) return const {};
    return ne.likedSongKeys
        .map((k) => int.tryParse(k.split(':').last) ?? 0)
        .where((id) => id > 0)
        .toSet();
  }

  List<PlaylistItem> playlistsFor(MusicPlatform p) =>
      sessions[p]?.playlists ?? const [];

  List<PlaylistItem> createdPlaylistsFor(MusicPlatform p) =>
      sessions[p]?.createdPlaylists ?? const [];

  List<PlaylistItem> subscribedPlaylistsFor(MusicPlatform p) =>
      sessions[p]?.subscribedPlaylists ?? const [];

  List<AlbumItem> subscribedAlbumsFor(MusicPlatform p) =>
      sessions[p]?.subscribedAlbums ?? const [];

  PlaylistItem? favoritePlaylistFor(MusicPlatform p) =>
      sessions[p]?.favoritePlaylist;

  List<PlaylistItem> get allWritablePlaylists {
    final out = <PlaylistItem>[];
    for (final p in MusicPlatform.values) {
      final session = sessions[p];
      if (session != null) {
        out.addAll(session.createdPlaylists);
      }
    }
    return out;
  }

  List<PlaylistItem> get createdPlaylists =>
      _primarySession?.createdPlaylists ?? const [];

  List<PlaylistItem> get subscribedPlaylists =>
      _primarySession?.subscribedPlaylists ?? const [];

  PlaylistItem? get favoritePlaylist => _primarySession?.favoritePlaylist;

  bool isPlaylistSaved(MediaTarget target) => subscribedPlaylistsFor(
        target.platform,
      ).any((item) => item.id == target.id);

  bool isOwnPlaylist(MediaTarget target) =>
      target.isLikedPlaylist ||
      createdPlaylistsFor(target.platform).any((item) => item.id == target.id);

  bool isSongLiked(SongItem song) {
    final session = sessions[song.platform];
    if (session == null) return false;
    return session.containsLikedSong(song);
  }

  int versionForTarget(MediaTarget target) =>
      playlistVersions[target.stableKey] ?? 0;

  AuthState copyWith({
    Map<MusicPlatform, PlatformAccountSession>? sessions,
    Map<String, int>? playlistVersions,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return AuthState(
      sessions: sessions ?? this.sessions,
      playlistVersions: playlistVersions ?? this.playlistVersions,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  final _netease = NeteaseClient.instance;
  final _qq = QQMusicClient.instance;
  final _kugou = KugouClient.instance;
  final _platformService = MusicPlatformService.instance;

  @override
  AuthState build() {
    Future.microtask(restoreSession);
    return const AuthState(isLoading: true);
  }

  Future<void> restoreSession() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await Future.wait([
        _netease.init().catchError((_) {}),
        _qq.ensureInitialized().catchError((_) {}),
        _kugou.ensureInitialized().catchError((_) {}),
      ]);

      final loaded = await Future.wait([
        _restoreNeteaseSession(),
        _restoreQqSession(),
        _restoreKugouSession(),
      ]);

      final nextSessions = <MusicPlatform, PlatformAccountSession>{};
      for (final s in loaded) {
        if (s != null) nextSessions[s.platform] = s;
      }

      state = state.copyWith(
        sessions: nextSessions,
        isLoading: false,
        clearError: true,
      );

      // Ensure active platform points to a logged-in platform when single-platform mode is active.
      final settings = ref.read(settingsProvider);
      if (nextSessions.isNotEmpty && !nextSessions.containsKey(settings.activePlatform)) {
        await ref
            .read(settingsProvider.notifier)
            .setActivePlatform(nextSessions.keys.first);
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: '恢复登录状态失败: $e');
    }
  }

  Future<PlatformAccountSession?> _restoreNeteaseSession() async {
    try {
      final user = await _netease.getAccount();
      if (user == null) return null;
      return await _loadNeteaseSessionData(user);
    } catch (_) {
      return null;
    }
  }

  Future<PlatformAccountSession?> _restoreQqSession() async {
    try {
      if (!_qq.isLoggedIn) return null;
      final user = await _qq.fetchUserProfile();
      if (user == null) return null;
      return await _loadQqSessionData(user);
    } catch (_) {
      return _qq.cachedProfile != null
          ? PlatformAccountSession(
              platform: MusicPlatform.qq,
              user: _qq.cachedProfile!,
            )
          : null;
    }
  }

  Future<PlatformAccountSession?> _restoreKugouSession() async {
    try {
      if (!_kugou.isLoggedIn) return null;
      final user = await _kugou.fetchUserProfile();
      if (user == null) return null;
      return await _loadKugouSessionData(user);
    } catch (_) {
      return _kugou.cachedProfile != null
          ? PlatformAccountSession(
              platform: MusicPlatform.kugou,
              user: _kugou.cachedProfile!,
            )
          : null;
    }
  }

  Future<PlatformAccountSession> _loadNeteaseSessionData(
    UserProfile user,
  ) async {
    final results = await Future.wait([
      _netease.getUserPlaylists(user.userId).catchError((_) => <PlaylistItem>[]),
      _netease.getLikedSongIds(user.userId).catchError((_) => <int>{}),
      _netease.getSubscribedAlbums().catchError((_) => <AlbumItem>[]),
    ]);
    final playlists = (results[0] as List<PlaylistItem>).map((p) {
      final isLiked = p.specialType == 5;
      return PlaylistItem(
        id: p.id,
        name: p.name,
        coverImgUrl: p.coverImgUrl,
        description: p.description,
        trackCount: p.trackCount,
        playCount: p.playCount,
        creatorName: p.creatorName,
        creatorUserId: p.creatorUserId,
        specialType: p.specialType,
        isSubscribed: p.isSubscribed,
        platform: MusicPlatform.netease,
        sourceId: '${p.id}',
        isLikedPlaylist: isLiked,
      );
    }).toList();
    final likedIds = results[1] as Set<int>;
    final likedKeys = <String>{
      for (final id in likedIds) ...['W:$id', 'W_id:$id'],
    };
    return PlatformAccountSession(
      platform: MusicPlatform.netease,
      user: UserProfile(
        userId: user.userId,
        nickname: user.nickname,
        avatarUrl: user.avatarUrl,
        signature: user.signature,
        vipType: user.vipType,
        platform: MusicPlatform.netease,
      ),
      playlists: playlists,
      subscribedAlbums: results[2] as List<AlbumItem>,
      likedSongKeys: likedKeys,
    );
  }

  Future<PlatformAccountSession> _loadQqSessionData(UserProfile user) async {
    final results = await Future.wait([
      _qq.getUserPlaylists().catchError((_) => <PlaylistItem>[]),
      _qq.getSubscribedAlbums().catchError((_) => <AlbumItem>[]),
      _qq.getLikedSongKeys().catchError((_) => <String>{}),
    ]);
    final likedRaw = results[2] as Set<String>;
    return PlatformAccountSession(
      platform: MusicPlatform.qq,
      user: user,
      playlists: results[0] as List<PlaylistItem>,
      subscribedAlbums: results[1] as List<AlbumItem>,
      likedSongKeys: likedRaw,
    );
  }

  Future<PlatformAccountSession> _loadKugouSessionData(UserProfile user) async {
    final playlists = await _kugou.getUserPlaylists().catchError((_) => <PlaylistItem>[]);
    final likedKeys = await _kugou.getLikedSongKeys().catchError((_) => <String>{});
    return PlatformAccountSession(
      platform: MusicPlatform.kugou,
      user: user,
      playlists: playlists,
      subscribedAlbums: const [],
      likedSongKeys: likedKeys,
    );
  }

  void _setSession(PlatformAccountSession session) {
    final next = Map<MusicPlatform, PlatformAccountSession>.from(state.sessions);
    next[session.platform] = session;
    state = state.copyWith(sessions: next, isLoading: false, clearError: true);
  }

  void _bumpTargetVersion(MediaTarget target) {
    final next = Map<String, int>.from(state.playlistVersions);
    next[target.stableKey] = (next[target.stableKey] ?? 0) + 1;
    state = state.copyWith(playlistVersions: next);
  }

  Future<void> refreshPlaylists([MusicPlatform? platform]) async {
    final targets = platform != null
        ? (state.sessions[platform] != null ? [platform] : const <MusicPlatform>[])
        : state.sessions.keys.toList();
    for (final p in targets) {
      final current = state.sessions[p];
      if (current == null) continue;
      try {
        final reloaded = switch (p) {
          MusicPlatform.netease => await _loadNeteaseSessionData(current.user),
          MusicPlatform.qq => await _loadQqSessionData(current.user),
          MusicPlatform.kugou => await _loadKugouSessionData(current.user),
        };
        _setSession(reloaded);
      } catch (_) {}
    }
  }

  Future<void> refreshSubscribedAlbums([MusicPlatform? platform]) async {
    await refreshPlaylists(platform);
  }

  Future<bool> loginWithCookie(
    String rawCookie, {
    MusicPlatform platform = MusicPlatform.netease,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      PlatformAccountSession session;
      switch (platform) {
        case MusicPlatform.netease:
          final user = await _netease.loginWithCookie(rawCookie);
          if (user == null) {
            state = state.copyWith(
              isLoading: false,
              error: 'Cookie 无效或已过期，请检查 MUSIC_U',
            );
            return false;
          }
          session = await _loadNeteaseSessionData(user);
        case MusicPlatform.qq:
          final user = await _qq.loginWithCookie(rawCookie);
          if (user == null) {
            state = state.copyWith(isLoading: false, error: 'QQ 音乐 Cookie 登录失败');
            return false;
          }
          session = await _loadQqSessionData(user);
        case MusicPlatform.kugou:
          final user = await _kugou.loginWithCookie(rawCookie);
          if (user == null) {
            state = state.copyWith(isLoading: false, error: '酷狗 Cookie 登录失败');
            return false;
          }
          session = await _loadKugouSessionData(user);
      }
      _setSession(session);
      await ref.read(settingsProvider.notifier).setActivePlatform(platform);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Cookie 登录失败: $e');
      return false;
    }
  }

  Future<void> onQrLoginSuccess([
    MusicPlatform platform = MusicPlatform.netease,
  ]) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final loaded = switch (platform) {
        MusicPlatform.netease => await _restoreNeteaseSession(),
        MusicPlatform.qq => await _restoreQqSession(),
        MusicPlatform.kugou => await _restoreKugouSession(),
      };
      if (loaded != null) {
        _setSession(loaded);
        await ref.read(settingsProvider.notifier).setActivePlatform(platform);
      } else {
        state = state.copyWith(isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: '登录后同步信息失败: $e');
    }
  }

  /// Legacy wrapper kept for NetEase callers using bare songId.
  Future<({bool ok, String message})> toggleLike(int songId) {
    return toggleLikeSong(
      SongItem(
        id: songId,
        name: '',
        artists: const [],
        album: const AlbumItem(id: 0, name: '', picUrl: ''),
        duration: Duration.zero,
        platform: MusicPlatform.netease,
        sourceId: '$songId',
      ),
    );
  }

  /// Likes or unlikes [song] strictly in its owning platform's 「我喜欢的音乐」.
  Future<({bool ok, String message})> toggleLikeSong(SongItem song) async {
    final platform = song.platform;
    final session = state.sessions[platform];
    if (session == null) {
      return (ok: false, message: '请先登录${platform.label}账号后再收藏该平台歌曲');
    }
    if (song.isLocal || !song.hasIdentity) {
      return (ok: false, message: '本地曲目暂不支持同步到云端喜欢列表');
    }

    final previousKeys = Set<String>.from(session.likedSongKeys);
    final currentlyLiked = session.containsLikedSong(song);
    final updatedKeys = Set<String>.from(previousKeys);
    if (currentlyLiked) {
      updatedKeys.remove(song.uniqueKey);
      if (song.id > 0) updatedKeys.remove('${platform.code}_id:${song.id}');
    } else {
      updatedKeys.add(song.uniqueKey);
      if (song.id > 0) updatedKeys.add('${platform.code}_id:${song.id}');
    }
    _setSession(session.copyWith(likedSongKeys: updatedKeys));

    final favPlaylist = session.favoritePlaylist;
    late final ({bool ok, String? error}) res;
    switch (platform) {
      case MusicPlatform.netease:
        res = await _netease.likeSong(
          song.id,
          like: !currentlyLiked,
          favoritePlaylistId: favPlaylist?.id,
        );
      case MusicPlatform.qq:
        res = await _qq.likeSong(song, like: !currentlyLiked);
      case MusicPlatform.kugou:
        res = await _kugou.likeSong(song, like: !currentlyLiked);
    }

    if (!res.ok) {
      _setSession(session.copyWith(likedSongKeys: previousKeys));
      return (ok: false, message: res.error ?? '喜欢操作失败');
    }

    if (favPlaylist != null) {
      _bumpTargetVersion(favPlaylist.toTarget());
    }
    await refreshPlaylists(platform);
    return (
      ok: true,
      message: currentlyLiked
          ? '已从${platform.shortLabel}「我喜欢的音乐」移除'
          : '已添加到${platform.shortLabel}「我喜欢的音乐」',
    );
  }

  /// Legacy NetEase-only helper.
  Future<({bool ok, String message})> addSongToPlaylist(
    int playlistId,
    int songId,
    String playlistName,
  ) {
    return addSongToPlaylistItem(
      PlaylistItem(
        id: playlistId,
        name: playlistName,
        coverImgUrl: '',
        platform: MusicPlatform.netease,
        sourceId: '$playlistId',
      ),
      SongItem(
        id: songId,
        name: '',
        artists: const [],
        album: const AlbumItem(id: 0, name: '', picUrl: ''),
        duration: Duration.zero,
        platform: MusicPlatform.netease,
        sourceId: '$songId',
      ),
    );
  }

  /// Adds [song] to [targetPlaylist]. If [song.platform] differs from
  /// [targetPlaylist.platform], automatically searches for the same or
  /// substitute track on [targetPlaylist.platform].
  Future<({bool ok, String message})> addSongToPlaylistItem(
    PlaylistItem targetPlaylist,
    SongItem song,
  ) async {
    final targetPlatform = targetPlaylist.platform;
    if (!state.isPlatformLoggedIn(targetPlatform)) {
      return (ok: false, message: '请先登录${targetPlatform.label}账号');
    }
    if (song.isLocal || !song.hasIdentity) {
      return (ok: false, message: '本地曲目不支持直接添加到云端歌单');
    }

    var trackToAdd = song;
    String? substituteLabel;
    if (song.platform != targetPlatform) {
      final matched = await _platformService.findSubstituteSong(
        song,
        targetPlatform,
      );
      if (matched == null) {
        return (
          ok: false,
          message:
              '在${targetPlatform.label}未找到「${song.name}」的相同或平替歌曲，无法加入该歌单',
        );
      }
      trackToAdd = matched;
      substituteLabel = '${matched.name} - ${matched.artistNames}';
    }

    final res = await _addTracks(targetPlaylist, [trackToAdd]);
    if (!res.ok) {
      return (ok: false, message: res.error ?? '添加失败');
    }
    _bumpTargetVersion(targetPlaylist.toTarget());
    await refreshPlaylists(targetPlatform);
    if (substituteLabel != null) {
      return (
        ok: true,
        message:
            '已自动匹配${targetPlatform.shortLabel}音源「$substituteLabel」并加入「${targetPlaylist.name}」',
      );
    }
    return (
      ok: true,
      message: res.error ?? '已添加到歌单「${targetPlaylist.name}」',
    );
  }

  /// All [songs] have to be from the platform of [playlist].
  Future<({bool ok, String? error})> _addTracks(
    PlaylistItem playlist,
    List<SongItem> songs,
  ) =>
      switch (playlist.platform) {
        MusicPlatform.netease => _netease.manipulatePlaylistTracks(
            playlistId: playlist.id,
            songIds: [for (final song in songs) song.id],
            add: true,
          ),
        MusicPlatform.qq => _qq.manipulatePlaylistTracks(
            playlist: playlist,
            songs: songs,
            add: true,
          ),
        MusicPlatform.kugou => _kugou.manipulatePlaylistTracks(
            playlist: playlist,
            songs: songs,
            add: true,
          ),
      };

  /// Adds all [songs] that [playlist] does not have yet, keeping their order.
  /// Songs from other platforms are replaced with the same song on this one.
  Future<({bool ok, String message})> addSongsToPlaylistItem(
    PlaylistItem playlist,
    List<SongItem> songs, {
    bool isNew = false,
  }) async {
    final platform = playlist.platform;
    if (!state.isPlatformLoggedIn(platform)) {
      return (ok: false, message: '请先登录${platform.label}账号');
    }
    var known = const <String>{};
    if (!isNew) {
      try {
        final detail =
            await _platformService.getPlaylistDetail(playlist.toTarget());
        known = {for (final song in detail.tracks) song.uniqueKey};
      } catch (_) {
        // The platform itself also refuses songs it already has.
      }
    }

    final batch = await collectForPlatform(
      songs,
      platform,
      known: known,
      findSubstitute: _platformService.findSubstituteSong,
    );
    final name = playlist.name;
    if (batch.songs.isEmpty) {
      return batch.missing == 0
          ? (ok: true, message: '「$name」里已经有这些歌了')
          : (ok: false, message: '在${platform.label}没有找到这些歌');
    }

    // NetEase puts every song above the ones before it, so the last goes first.
    final ordered = platform == MusicPlatform.netease
        ? batch.songs.reversed.toList()
        : batch.songs;
    var added = 0;
    String? error;
    for (var i = 0; i < ordered.length; i += _tracksPerRequest) {
      final part = ordered.skip(i).take(_tracksPerRequest).toList();
      final res = await _addTracks(playlist, part);
      if (!res.ok) {
        error = res.error;
        break;
      }
      added += part.length;
    }
    if (added > 0) {
      _bumpTargetVersion(playlist.toTarget());
      await refreshPlaylists(platform);
    }
    if (error != null) {
      return (
        ok: false,
        message: added > 0 ? '只收藏了 $added 首：$error' : '收藏失败：$error',
      );
    }
    return (
      ok: true,
      message: [
        '已收藏 $added 首到「$name」',
        if (batch.missing > 0) '${batch.missing} 首在${platform.label}没有找到',
      ].join('，'),
    );
  }

  static const int _tracksPerRequest = 200;

  /// Saves somebody else's [playlist] to the account, or removes it.
  Future<({bool ok, String message})> setPlaylistSaved(
    PlaylistItem playlist, {
    required bool saved,
  }) async {
    final platform = playlist.platform;
    final session = state.sessions[platform];
    if (session == null) {
      return (ok: false, message: '请先登录${platform.label}账号');
    }
    final res = await switch (platform) {
      MusicPlatform.netease =>
        _netease.setPlaylistSaved(playlist.id, saved: saved),
      MusicPlatform.qq => _qq.setPlaylistSaved(playlist.id, saved: saved),
      // Its only interface for this also creates playlists; too easy to get
      // wrong without an official description.
      MusicPlatform.kugou => Future.value(
          (ok: false, error: '酷狗音乐暂不支持在第三方客户端收藏歌单'),
        ),
    };
    if (!res.ok) return (ok: false, message: res.error ?? '操作失败');

    // Shown right away: the platform's own list can lag behind a little.
    final current = state.sessions[platform] ?? session;
    final others = [
      for (final item in current.playlists)
        if (item.id != playlist.id) item,
    ];
    _setSession(
      current.copyWith(
        playlists: [
          ...others.where((item) => !item.isSubscribed),
          if (saved) playlist.copyWith(isSubscribed: true),
          ...others.where((item) => item.isSubscribed),
        ],
      ),
    );
    return (ok: true, message: saved ? '已收藏到「我收藏的歌单」' : '已取消收藏');
  }

  Future<({bool ok, String message})> removeSongFromPlaylist(
    int playlistId,
    int songId,
  ) {
    return removeSongFromPlaylistItem(
      PlaylistItem(
        id: playlistId,
        name: '',
        coverImgUrl: '',
        platform: MusicPlatform.netease,
        sourceId: '$playlistId',
      ),
      SongItem(
        id: songId,
        name: '',
        artists: const [],
        album: const AlbumItem(id: 0, name: '', picUrl: ''),
        duration: Duration.zero,
        platform: MusicPlatform.netease,
        sourceId: '$songId',
      ),
    );
  }

  Future<({bool ok, String message})> removeSongFromPlaylistItem(
    PlaylistItem playlist,
    SongItem song,
  ) async {
    final platform = playlist.platform;
    if (!state.isPlatformLoggedIn(platform)) {
      return (ok: false, message: '请先登录${platform.label}账号');
    }
    late final ({bool ok, String? error}) res;
    switch (platform) {
      case MusicPlatform.netease:
        res = await _netease.manipulatePlaylistTracks(
          playlistId: playlist.id,
          songIds: [song.id],
          add: false,
        );
      case MusicPlatform.qq:
        res = await _qq.manipulatePlaylistTracks(
          playlist: playlist,
          songs: [song],
          add: false,
        );
      case MusicPlatform.kugou:
        res = await _kugou.manipulatePlaylistTracks(
          playlist: playlist,
          songs: [song],
          add: false,
        );
    }
    if (!res.ok) {
      return (ok: false, message: res.error ?? '移除失败');
    }
    _bumpTargetVersion(playlist.toTarget());
    await refreshPlaylists(platform);
    return (ok: true, message: '已从当前歌单移除');
  }

  Future<({bool ok, PlaylistItem? playlist, String message})> createPlaylist(
    String name, {
    MusicPlatform platform = MusicPlatform.netease,
  }) async {
    if (!state.isPlatformLoggedIn(platform)) {
      return (
        ok: false,
        playlist: null,
        message: '请先登录${platform.label}账号',
      );
    }
    switch (platform) {
      case MusicPlatform.netease:
        final res = await _netease.createPlaylist(name);
        if (!res.ok || res.playlist == null) {
          return (
            ok: false,
            playlist: null,
            message: res.error ?? '创建歌单失败',
          );
        }
        await refreshPlaylists(platform);
        return (
          ok: true,
          playlist: res.playlist,
          message: '已创建歌单「${res.playlist!.name}」',
        );
      case MusicPlatform.qq:
        final res = await _qq.createPlaylist(name);
        if (!res.ok || res.playlist == null) {
          return (
            ok: false,
            playlist: null,
            message: res.error ?? '创建 QQ 歌单失败',
          );
        }
        await refreshPlaylists(platform);
        return (
          ok: true,
          playlist: res.playlist,
          message: '已创建 QQ 歌单「${res.playlist!.name}」',
        );
      case MusicPlatform.kugou:
        return (
          ok: false,
          playlist: null,
          message: '酷狗音乐暂不支持在第三方客户端新建歌单，请先在酷狗 App 创建',
        );
    }
  }

  Future<void> logout([MusicPlatform? platform]) async {
    if (platform == null) {
      await Future.wait([
        _netease.logout(),
        _qq.logout(),
        _kugou.logout(),
      ]);
      state = const AuthState(isLoading: false);
      return;
    }
    switch (platform) {
      case MusicPlatform.netease:
        await _netease.logout();
      case MusicPlatform.qq:
        await _qq.logout();
      case MusicPlatform.kugou:
        await _kugou.logout();
    }
    final next = Map<MusicPlatform, PlatformAccountSession>.from(state.sessions);
    next.remove(platform);
    state = state.copyWith(sessions: next);

    final settings = ref.read(settingsProvider);
    if (settings.activePlatform == platform && next.isNotEmpty) {
      await ref
          .read(settingsProvider.notifier)
          .setActivePlatform(next.keys.first);
    }
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
