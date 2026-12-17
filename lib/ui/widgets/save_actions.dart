import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/queue_source.dart';
import '../../theme/apple_music_theme.dart';
import '../pages/login_dialog.dart';
import 'album_art.dart';
import 'song_context_menu.dart';

/// Charts of QQ and Kugou are no playlists and cannot be saved as such, only
/// their songs can.
bool _canSaveWhole(PlaylistItem playlist) => switch (playlist.platform) {
      MusicPlatform.netease => true,
      MusicPlatform.qq => !playlist.isChart,
      MusicPlatform.kugou => false,
    };

Future<bool> _ensureLogin(
  BuildContext context,
  WidgetRef ref,
  MusicPlatform platform,
) async {
  if (ref.read(authProvider).isPlatformLoggedIn(platform)) return true;
  await showDialog<bool>(
    context: context,
    builder: (_) => LoginDialog(initialPlatform: platform),
  );
  return context.mounted &&
      ref.read(authProvider).isPlatformLoggedIn(platform);
}

/// Saves [playlist] to the account, or removes it when it already is there.
/// Falls back to saving [loadSongs] when the platform does not go along.
Future<void> togglePlaylistSaved(
  BuildContext context,
  WidgetRef ref,
  PlaylistItem playlist, {
  required Future<List<SongItem>> Function() loadSongs,
}) async {
  if (!await _ensureLogin(context, ref, playlist.platform)) return;
  final auth = ref.read(authProvider);
  final isSaved = auth.isPlaylistSaved(playlist.toTarget());
  String? problem;
  if (isSaved || _canSaveWhole(playlist)) {
    final res = await ref
        .read(authProvider.notifier)
        .setPlaylistSaved(playlist, saved: !isSaved);
    if (!context.mounted) return;
    if (res.ok || isSaved) {
      showAppToast(context, res.message);
      return;
    }
    problem = res.message;
  }
  final List<SongItem> songs;
  try {
    songs = await loadSongs();
  } catch (_) {
    if (context.mounted) showAppToast(context, problem ?? '歌单没有加载出来');
    return;
  }
  if (!context.mounted) return;
  if (songs.isEmpty) {
    showAppToast(context, problem ?? '这个歌单里没有歌曲');
    return;
  }
  await showSaveSongsSheet(
    context,
    ref,
    songs: songs,
    suggestedName: playlist.name,
    note: problem == null ? null : '没能直接收藏（$problem），可以把歌曲存进自己的歌单',
  );
}

/// Puts all [songs] into one of the listener's playlists, or into a new one
/// called [suggestedName].
Future<void> showSaveSongsSheet(
  BuildContext context,
  WidgetRef ref, {
  required List<SongItem> songs,
  required String suggestedName,
  String? note,
}) async {
  if (songs.isEmpty) return;
  var auth = ref.read(authProvider);
  if (!auth.isLoggedIn) {
    if (!await _ensureLogin(context, ref, songs.first.platform)) return;
    auth = ref.read(authProvider);
  }
  if (!context.mounted) return;

  final choice = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _SaveSongsSheet(
      auth: auth,
      songs: songs,
      suggestedName: suggestedName,
      note: note,
    ),
  );
  if (choice == null || !context.mounted) return;

  if (choice is MusicPlatform) {
    await _createAndFill(context, ref, songs, suggestedName, choice);
  } else if (choice is PlaylistItem) {
    await _fill(context, ref, songs, choice);
  }
}

/// Saves [songs] as a playlist of their own, which the listener gets to name.
Future<void> saveAsNewPlaylist(
  BuildContext context,
  WidgetRef ref, {
  required List<SongItem> songs,
  required String suggestedName,
}) async {
  if (songs.isEmpty) return;
  if (!ref.read(authProvider).isLoggedIn &&
      !await _ensureLogin(context, ref, songs.first.platform)) {
    return;
  }
  if (!context.mounted) return;
  final platform = _creatablePlatforms(ref.read(authProvider), songs).firstOrNull;
  if (platform != null) {
    await _createAndFill(context, ref, songs, suggestedName, platform);
  } else {
    await showSaveSongsSheet(
      context,
      ref,
      songs: songs,
      suggestedName: suggestedName,
      note: '酷狗音乐不支持在这里新建歌单，可以存进已有的',
    );
  }
}

/// Platforms that let the app create playlists, the one with most of [songs]
/// first.
List<MusicPlatform> _creatablePlatforms(AuthState auth, List<SongItem> songs) {
  int count(MusicPlatform platform) =>
      songs.where((song) => song.platform == platform).length;
  return auth.loggedInPlatforms
      .where((platform) => platform != MusicPlatform.kugou)
      .toList()
    ..sort((a, b) => count(b).compareTo(count(a)));
}

Future<void> _createAndFill(
  BuildContext context,
  WidgetRef ref,
  List<SongItem> songs,
  String suggestedName,
  MusicPlatform platform,
) async {
  final name =
      await showCreatePlaylistDialog(context, initialName: suggestedName);
  if (name == null || name.isEmpty || !context.mounted) return;
  final created = await ref
      .read(authProvider.notifier)
      .createPlaylist(name, platform: platform);
  if (!context.mounted) return;
  final playlist = created.playlist;
  if (!created.ok || playlist == null) {
    showAppToast(context, created.message);
    return;
  }
  await _fill(context, ref, songs, playlist, isNew: true);
}

Future<void> _fill(
  BuildContext context,
  WidgetRef ref,
  List<SongItem> songs,
  PlaylistItem playlist, {
  bool isNew = false,
}) async {
  showAppToast(context, '正在收藏 ${songs.length} 首歌…');
  final res = await ref
      .read(authProvider.notifier)
      .addSongsToPlaylistItem(playlist, songs, isNew: isNew);
  if (context.mounted) showAppToast(context, res.message);
}

class _SaveSongsSheet extends StatelessWidget {
  final AuthState auth;
  final List<SongItem> songs;
  final String suggestedName;
  final String? note;

  const _SaveSongsSheet({
    required this.auth,
    required this.songs,
    required this.suggestedName,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final creatable = _creatablePlatforms(auth, songs);
    final several = auth.loggedInPlatforms.length > 1;
    final own = auth.allWritablePlaylists;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              const SheetGrabber(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '收藏 ${songs.length} 首歌到',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        note!,
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    for (final platform in creatable)
                      _SheetRow(
                        leading: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: p.accentGradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const SizedBox.square(
                            dimension: 46,
                            child: Icon(
                              CupertinoIcons.plus,
                              size: 21,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        title: several
                            ? '新建${platform.shortLabel}歌单'
                            : '新建歌单',
                        subtitle: suggestedName,
                        onTap: () => Navigator.of(context).pop(platform),
                      ),
                    for (final playlist in own)
                      _SheetRow(
                        leading: AlbumArt(
                          url: playlist.coverImgUrl,
                          size: 46,
                          borderRadius: 12,
                        ),
                        title: playlist.name,
                        subtitle: [
                          if (several) playlist.platform.label,
                          '${playlist.trackCount} 首',
                        ].join(' · '),
                        onTap: () => Navigator.of(context).pop(playlist),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The short bar at the top of a sheet that can be dragged away.
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 38,
        height: 4,
        decoration: BoxDecoration(
          color: context.palette.textTertiary.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SheetRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quick actions for a playlist card, opened with a long press.
Future<void> showPlaylistMenu(
  BuildContext context,
  WidgetRef ref,
  PlaylistItem playlist,
) async {
  final target = playlist.toTarget();
  final auth = ref.read(authProvider);
  final isSaved = auth.isPlaylistSaved(target);
  Future<List<SongItem>> loadSongs() async =>
      (await ref.read(playlistDetailProvider(target).future)).tracks;

  final action = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) {
      final p = context.palette;
      Widget row(String id, IconData icon, String label) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 22),
            leading: Icon(icon, size: 20, color: p.accent),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
                color: p.textPrimary,
              ),
            ),
            onTap: () => Navigator.of(context).pop(id),
          );
      return Material(
        color: p.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              const SheetGrabber(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Row(
                  children: [
                    AlbumArt(
                      url: playlist.coverImgUrl,
                      size: 54,
                      borderRadius: 13,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Text(
                        playlist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              row('play', CupertinoIcons.play_fill, '播放'),
              row('shuffle', CupertinoIcons.shuffle, '随机播放'),
              if (!auth.isOwnPlaylist(target))
                row(
                  'save',
                  isSaved ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
                  isSaved ? '取消收藏歌单' : '收藏歌单',
                ),
              row('copy', CupertinoIcons.text_badge_plus, '把歌曲全部收藏到我的歌单'),
              row('open', CupertinoIcons.arrow_right_circle, '查看歌单'),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
  if (action == null || !context.mounted) return;
  if (action == 'open') {
    ref.read(navigationProvider.notifier).openPlaylistItem(playlist);
    return;
  }
  if (action == 'save') {
    await togglePlaylistSaved(context, ref, playlist, loadSongs: loadSongs);
    return;
  }
  try {
    final songs = await loadSongs();
    if (!context.mounted || songs.isEmpty) return;
    if (action == 'copy') {
      await showSaveSongsSheet(
        context,
        ref,
        songs: songs,
        suggestedName: playlist.name,
      );
    } else {
      await ref.read(playerProvider.notifier).playQueue(
            action == 'shuffle' ? (songs.toList()..shuffle()) : songs,
            source: QueueSource.playlist(playlist),
          );
    }
  } catch (_) {
    if (context.mounted) showAppToast(context, '歌单没有加载出来，请稍后再试');
  }
}

/// `每日推荐 12月16日`, so that the days stay apart in the library.
String datedName(String title, [DateTime? day]) {
  final date = day ?? DateTime.now();
  return '$title ${date.month}月${date.day}日';
}
