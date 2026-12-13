import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/netease_client.dart';
import '../models/music_models.dart';

class AuthState {
  final UserProfile? user;
  final List<PlaylistItem> playlists;
  final List<AlbumItem> subscribedAlbums;
  final Set<int> likedSongIds;
  final Map<int, int> playlistVersions;
  final bool isLoading;
  final String? error;

  const AuthState({
    this.user,
    this.playlists = const [],
    this.subscribedAlbums = const [],
    this.likedSongIds = const {},
    this.playlistVersions = const {},
    this.isLoading = false,
    this.error,
  });

  bool get isLoggedIn => user != null;

  List<PlaylistItem> get createdPlaylists => playlists
      .where((p) =>
          !p.isSubscribed &&
          (user == null ||
              p.creatorUserId == 0 ||
              p.creatorUserId == user!.userId))
      .toList();

  List<PlaylistItem> get subscribedPlaylists => playlists
      .where((p) =>
          p.isSubscribed ||
          (user != null &&
              p.creatorUserId != 0 &&
              p.creatorUserId != user!.userId))
      .toList();

  PlaylistItem? get favoritePlaylist {
    for (final p in createdPlaylists) {
      if (p.specialType == 5) return p;
    }
    return createdPlaylists.isNotEmpty
        ? createdPlaylists.first
        : (playlists.isNotEmpty ? playlists.first : null);
  }

  AuthState copyWith({
    UserProfile? user,
    bool clearUser = false,
    List<PlaylistItem>? playlists,
    List<AlbumItem>? subscribedAlbums,
    Set<int>? likedSongIds,
    Map<int, int>? playlistVersions,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      playlists: playlists ?? this.playlists,
      subscribedAlbums: subscribedAlbums ?? this.subscribedAlbums,
      likedSongIds: likedSongIds ?? this.likedSongIds,
      playlistVersions: playlistVersions ?? this.playlistVersions,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  final _client = NeteaseClient.instance;

  @override
  AuthState build() {
    Future.microtask(restoreSession);
    return const AuthState(isLoading: true);
  }

  Future<void> restoreSession() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _client.init();
      final user = await _client.getAccount();
      if (user != null) {
        await _loadUserLibrary(user);
      } else {
        state = state.copyWith(
          clearUser: true,
          playlists: const [],
          subscribedAlbums: const [],
          likedSongIds: const {},
          isLoading: false,
        );
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: '恢复登录状态失败: $e');
    }
  }

  Future<void> _loadUserLibrary(UserProfile user) async {
    final results = await Future.wait([
      _client.getUserPlaylists(user.userId),
      _client.getLikedSongIds(user.userId),
      _client.getSubscribedAlbums().catchError((_) => <AlbumItem>[]),
    ]);
    state = state.copyWith(
      user: user,
      playlists: results[0] as List<PlaylistItem>,
      likedSongIds: results[1] as Set<int>,
      subscribedAlbums: results[2] as List<AlbumItem>,
      isLoading: false,
      clearError: true,
    );
  }

  Future<void> refreshPlaylists() async {
    final user = state.user;
    if (user == null) return;
    try {
      final list = await _client.getUserPlaylists(user.userId);
      state = state.copyWith(playlists: list);
    } catch (_) {}
  }

  Future<void> refreshSubscribedAlbums() async {
    final user = state.user;
    if (user == null) return;
    try {
      final albums = await _client.getSubscribedAlbums();
      state = state.copyWith(subscribedAlbums: albums);
    } catch (_) {}
  }

  void _bumpPlaylistVersion(int playlistId) {
    final next = Map<int, int>.from(state.playlistVersions);
    next[playlistId] = (next[playlistId] ?? 0) + 1;
    state = state.copyWith(playlistVersions: next);
  }

  Future<bool> loginWithCookie(String musicU) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final user = await _client.loginWithCookie(musicU);
      if (user == null) {
        state = state.copyWith(
          isLoading: false,
          error: 'Cookie 无效或已过期，请检查 MUSIC_U',
        );
        return false;
      }
      await _loadUserLibrary(user);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Cookie 登录失败: $e');
      return false;
    }
  }

  Future<void> onQrLoginSuccess() async {
    await restoreSession();
  }

  Future<({bool ok, String message})> toggleLike(int songId) async {
    if (!state.isLoggedIn) {
      return (ok: false, message: '请先登录网易云账号后再喜欢歌曲');
    }
    if (songId <= 0) {
      return (ok: false, message: '本地曲目暂不支持同步到云端喜欢列表');
    }

    final previous = Set<int>.from(state.likedSongIds);
    final currentlyLiked = previous.contains(songId);
    final updated = Set<int>.from(previous);
    if (currentlyLiked) {
      updated.remove(songId);
    } else {
      updated.add(songId);
    }
    state = state.copyWith(likedSongIds: updated);

    final favPlaylist = state.favoritePlaylist;
    final res = await _client.likeSong(
      songId,
      like: !currentlyLiked,
      favoritePlaylistId: favPlaylist?.id,
    );
    if (!res.ok) {
      state = state.copyWith(likedSongIds: previous);
      return (ok: false, message: res.error ?? '喜欢操作失败');
    }

    // Refresh server liked IDs & favorite playlist detail cache so 「我喜欢的音乐」 updates immediately.
    try {
      final latestLiked = await _client.getLikedSongIds(state.user!.userId);
      state = state.copyWith(likedSongIds: latestLiked);
    } catch (_) {}
    if (favPlaylist != null) {
      _bumpPlaylistVersion(favPlaylist.id);
    }
    await refreshPlaylists();
    return (
      ok: true,
      message: currentlyLiked ? '已从「我喜欢的音乐」移除' : '已添加到「我喜欢的音乐」',
    );
  }

  Future<({bool ok, String message})> addSongToPlaylist(
    int playlistId,
    int songId,
    String playlistName,
  ) async {
    if (!state.isLoggedIn) {
      return (ok: false, message: '请先登录网易云账号');
    }
    if (songId <= 0) {
      return (ok: false, message: '本地曲目不支持直接添加到云端歌单');
    }
    final res = await _client.manipulatePlaylistTracks(
      playlistId: playlistId,
      songIds: [songId],
      add: true,
    );
    if (!res.ok) {
      return (ok: false, message: res.error ?? '添加失败');
    }
    _bumpPlaylistVersion(playlistId);
    await refreshPlaylists();
    return (
      ok: true,
      message: res.error ?? '已添加到歌单「$playlistName」',
    );
  }

  Future<({bool ok, String message})> removeSongFromPlaylist(
    int playlistId,
    int songId,
  ) async {
    if (!state.isLoggedIn) {
      return (ok: false, message: '请先登录网易云账号');
    }
    final res = await _client.manipulatePlaylistTracks(
      playlistId: playlistId,
      songIds: [songId],
      add: false,
    );
    if (!res.ok) {
      return (ok: false, message: res.error ?? '移除失败');
    }
    _bumpPlaylistVersion(playlistId);
    await refreshPlaylists();
    return (ok: true, message: '已从当前歌单移除');
  }

  Future<({bool ok, PlaylistItem? playlist, String message})> createPlaylist(
    String name,
  ) async {
    if (!state.isLoggedIn) {
      return (ok: false, playlist: null, message: '请先登录网易云账号');
    }
    final res = await _client.createPlaylist(name);
    if (!res.ok || res.playlist == null) {
      return (ok: false, playlist: null, message: res.error ?? '创建歌单失败');
    }
    await refreshPlaylists();
    return (
      ok: true,
      playlist: res.playlist,
      message: '已创建歌单「${res.playlist!.name}」',
    );
  }

  Future<void> logout() async {
    await _client.logout();
    state = const AuthState(isLoading: false);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
