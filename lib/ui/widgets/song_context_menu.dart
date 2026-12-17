import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/system/windows_system_service.dart';
import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/local_music_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../pages/login_dialog.dart';
import 'album_art.dart';
import 'sleep_timer_sheet.dart';

Future<void> showSongContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Offset globalPosition,
  required SongItem song,
  int? removablePlaylistId,
  PlaylistItem? removablePlaylist,
  bool isLocalList = false,
  VoidCallback? onRemoveLocal,
  VoidCallback? onRemoveFromCloud,
  bool showSleepTimer = false,
}) async {
  if (isMobileUi(context)) {
    await _showMobileSongActionSheet(
      hostContext: context,
      ref: ref,
      song: song,
      showSleepTimer: showSleepTimer,
      removablePlaylistId: removablePlaylistId,
      removablePlaylist: removablePlaylist,
      isLocalList: isLocalList,
      onRemoveLocal: onRemoveLocal,
      onRemoveFromCloud: onRemoveFromCloud,
    );
    return;
  }

  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;

  late OverlayEntry entry;
  var closed = false;

  void dismiss() {
    if (closed) return;
    closed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (overlayContext) => _SongContextMenuOverlay(
      hostContext: context,
      ref: ref,
      anchor: globalPosition,
      song: song,
      removablePlaylistId: removablePlaylistId,
      removablePlaylist: removablePlaylist,
      isLocalList: isLocalList,
      onRemoveLocal: onRemoveLocal,
      onRemoveFromCloud: onRemoveFromCloud,
      onDismiss: dismiss,
    ),
  );

  overlay.insert(entry);
}

List<PlaylistItem> _collectWritablePlaylistsForMenu(
  AuthState auth,
  MusicPlatform songPlatform,
) {
  final all = auth.allWritablePlaylists
      .where((pl) => pl.id != auth.favoritePlaylistFor(pl.platform)?.id)
      .toList();
  all.sort((a, b) {
    final aMatch = a.platform == songPlatform ? 0 : 1;
    final bMatch = b.platform == songPlatform ? 0 : 1;
    return aMatch.compareTo(bMatch);
  });
  return all;
}

Future<void> _showMobileSongActionSheet({
  required BuildContext hostContext,
  required WidgetRef ref,
  required SongItem song,
  int? removablePlaylistId,
  PlaylistItem? removablePlaylist,
  bool isLocalList = false,
  VoidCallback? onRemoveLocal,
  VoidCallback? onRemoveFromCloud,
  bool showSleepTimer = false,
}) async {
  final auth = ref.read(authProvider);
  final localNotifier = ref.read(localMusicProvider.notifier);
  final playerState = ref.read(playerProvider);
  final isLiked = auth.isSongLiked(song);
  final downloadedPath = localNotifier.getDownloadedFilePath(
        song.id,
        uniqueKey: song.uniqueKey,
      ) ??
      (song.isLocal ? song.localPath : null);
  final isDownloaded = downloadedPath != null;

  void toast(String msg) {
    if (msg.isNotEmpty && hostContext.mounted) {
      showAppToast(hostContext, msg);
    }
  }

  Future<void> startDownload({AudioQuality? quality}) async {
    toast('开始下载「${song.name}」...');
    final res =
        await localNotifier.downloadSong(song, quality: quality);
    toast(res.message);
  }

  await showModalBottomSheet<void>(
    context: hostContext,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final p = sheetCtx.palette;
      var showQualityPicker = false;
      var showPlaylistPicker = false;
      var showArtistPicker = false;
      final validArtists = song.artists.where((a) => a.hasIdentity).toList();
      final canOpenAlbum = !song.isLocal && song.album.hasIdentity;
      final canOpenArtist = !song.isLocal && validArtists.isNotEmpty;
      final playlists = _collectWritablePlaylistsForMenu(auth, song.platform);

      return StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            color: p.surfaceCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: p.divider)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.textTertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      AlbumArt(url: song.coverUrl, size: 48, borderRadius: 8),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.name,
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
                              '${song.artistNames} · ${song.album.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(color: p.divider, height: 1),
                  if (showSleepTimer) ...[
                    _MobileActionTile(
                      icon: CupertinoIcons.moon_zzz,
                      label: '定时关闭',
                      trailing: const _SleepTimerState(),
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        if (hostContext.mounted) {
                          unawaited(showSleepTimerSheet(hostContext));
                        }
                      },
                    ),
                    Divider(color: p.divider, height: 1),
                  ],
                  _MobileActionTile(
                    icon: CupertinoIcons.play_fill,
                    label: '立即播放',
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      unawaited(ref.read(playerProvider.notifier).playSong(song));
                    },
                  ),
                  _MobileActionTile(
                    icon: CupertinoIcons.forward_end_fill,
                    label: '下一首播放',
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      final msg = await ref
                          .read(playerProvider.notifier)
                          .playNext(song);
                      toast(msg);
                    },
                  ),
                  _MobileActionTile(
                    icon: CupertinoIcons.text_badge_plus,
                    label: '添加到待播清单',
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      final msg = await ref
                          .read(playerProvider.notifier)
                          .addToQueue(song);
                      toast(msg);
                    },
                  ),
                  if (!song.isLocal) ...[
                    Divider(color: p.divider, height: 1),
                    if (canOpenAlbum)
                      _MobileActionTile(
                        icon: CupertinoIcons.music_albums,
                        label: '专辑 · ${song.album.name}',
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          ref
                              .read(navigationProvider.notifier)
                              .openAlbumItem(song.album);
                        },
                      ),
                    if (canOpenArtist) ...[
                      _MobileActionTile(
                        icon: CupertinoIcons.person_crop_circle,
                        label: '艺人 · ${song.artistNames}',
                        trailing: validArtists.length > 1
                            ? Icon(
                                showArtistPicker
                                    ? CupertinoIcons.chevron_up
                                    : CupertinoIcons.chevron_down,
                                size: 16,
                                color: p.textTertiary,
                              )
                            : null,
                        onTap: () {
                          if (validArtists.length == 1) {
                            Navigator.of(sheetCtx).pop();
                            ref
                                .read(navigationProvider.notifier)
                                .openArtistItem(validArtists.first);
                          } else {
                            setSheetState(
                              () => showArtistPicker = !showArtistPicker,
                            );
                          }
                        },
                      ),
                      if (showArtistPicker && validArtists.length > 1)
                        Container(
                          margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              for (final artist in validArtists)
                                _MobileActionTile(
                                  icon: CupertinoIcons.person_fill,
                                  label: artist.name,
                                  onTap: () {
                                    Navigator.of(sheetCtx).pop();
                                    ref
                                        .read(navigationProvider.notifier)
                                        .openArtistItem(artist);
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                    if (canOpenAlbum || canOpenArtist)
                      Divider(color: p.divider, height: 1),
                    _MobileActionTile(
                      icon: isDownloaded
                          ? CupertinoIcons.checkmark_circle_fill
                          : CupertinoIcons.arrow_down_circle,
                      label: isDownloaded
                          ? '已下载到本地'
                          : '下载到本地 (${playerState.preferredQuality.label})',
                      onTap: () async {
                        Navigator.of(sheetCtx).pop();
                        if (isDownloaded) {
                          if (Platform.isWindows) {
                            await WindowsSystemService.revealFile(downloadedPath);
                          } else {
                            toast('已保存在：$downloadedPath');
                          }
                        } else {
                          await startDownload();
                        }
                      },
                    ),
                    _MobileActionTile(
                      icon: CupertinoIcons.slider_horizontal_3,
                      label: '选择音质下载',
                      trailing: Icon(
                        showQualityPicker
                            ? CupertinoIcons.chevron_up
                            : CupertinoIcons.chevron_down,
                        size: 16,
                        color: p.textTertiary,
                      ),
                      onTap: () => setSheetState(
                        () => showQualityPicker = !showQualityPicker,
                      ),
                    ),
                    if (showQualityPicker)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final q in AudioQuality.values.reversed)
                              ActionChip(
                                label: Text('${q.label} · ${q.subtitle}'),
                                labelStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: p.textPrimary,
                                ),
                                backgroundColor: p.surfaceElevated,
                                side: BorderSide(color: p.divider),
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  unawaited(startDownload(quality: q));
                                },
                              ),
                          ],
                        ),
                      ),
                    _MobileActionTile(
                      icon: CupertinoIcons.folder_badge_plus,
                      label: '添加到歌单',
                      trailing: Icon(
                        showPlaylistPicker
                            ? CupertinoIcons.chevron_up
                            : CupertinoIcons.chevron_down,
                        size: 16,
                        color: p.textTertiary,
                      ),
                      onTap: () => setSheetState(
                        () => showPlaylistPicker = !showPlaylistPicker,
                      ),
                    ),
                    if (showPlaylistPicker)
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _MobileActionTile(
                              icon: CupertinoIcons.plus_circle_fill,
                              label: '新建歌单并添加',
                              onTap: () async {
                                Navigator.of(sheetCtx).pop();
                                final targetPlatform =
                                    song.platform == MusicPlatform.kugou
                                        ? (auth.isPlatformLoggedIn(
                                                MusicPlatform.netease)
                                            ? MusicPlatform.netease
                                            : (auth.loggedInPlatforms.isNotEmpty
                                                ? auth.loggedInPlatforms.first
                                                : MusicPlatform.netease))
                                        : song.platform;
                                if (!auth.isPlatformLoggedIn(targetPlatform)) {
                                  if (hostContext.mounted) {
                                    await showDialog<bool>(
                                      context: hostContext,
                                      builder: (_) => LoginDialog(
                                        initialPlatform: targetPlatform,
                                      ),
                                    );
                                  }
                                  return;
                                }
                                if (!hostContext.mounted) return;
                                final name = await showCreatePlaylistDialog(
                                  hostContext,
                                );
                                if (name == null || name.trim().isEmpty) return;
                                final created = await ref
                                    .read(authProvider.notifier)
                                    .createPlaylist(
                                      name,
                                      platform: targetPlatform,
                                    );
                                if (!created.ok || created.playlist == null) {
                                  toast(created.message);
                                  return;
                                }
                                final added = await ref
                                    .read(authProvider.notifier)
                                    .addSongToPlaylistItem(
                                      created.playlist!,
                                      song,
                                    );
                                toast(added.message);
                              },
                            ),
                            for (final pl in playlists)
                              _MobileActionTile(
                                icon: CupertinoIcons.music_note_list,
                                label: pl.platform == song.platform
                                    ? '[${pl.platform.code}] ${pl.name}'
                                    : '[${pl.platform.code}] ${pl.name} · 匹配平替',
                                onTap: () async {
                                  Navigator.of(sheetCtx).pop();
                                  if (pl.platform != song.platform) {
                                    toast(
                                      '正在${pl.platform.shortLabel}匹配「${song.name}」...',
                                    );
                                  }
                                  final res = await ref
                                      .read(authProvider.notifier)
                                      .addSongToPlaylistItem(pl, song);
                                  toast(res.message);
                                },
                              ),
                          ],
                        ),
                      ),
                    Divider(color: p.divider, height: 1),
                    _MobileActionTile(
                      icon: isLiked
                          ? CupertinoIcons.heart_slash
                          : CupertinoIcons.heart_fill,
                      label: isLiked
                          ? '从${song.platform.shortLabel}「我喜欢的音乐」移除'
                          : '添加到${song.platform.shortLabel}「我喜欢的音乐」',
                      onTap: () async {
                        Navigator.of(sheetCtx).pop();
                        if (!auth.isPlatformLoggedIn(song.platform)) {
                          if (hostContext.mounted) {
                            await showDialog<bool>(
                              context: hostContext,
                              builder: (_) => LoginDialog(
                                initialPlatform: song.platform,
                              ),
                            );
                          }
                          return;
                        }
                        final res = await ref
                            .read(authProvider.notifier)
                            .toggleLikeSong(song);
                        toast(res.message);
                      },
                    ),
                    if (song.artists.firstOrNull?.name case final artist?
                        when artist.isNotEmpty && artist != '未知歌手')
                      _MobileActionTile(
                        icon: CupertinoIcons.hand_thumbsdown,
                        label: '主页不再推荐 · $artist',
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          unawaited(
                            ref
                                .read(settingsProvider.notifier)
                                .setArtistMuted(artist, true),
                          );
                          toast('已减少推荐，可在主页的「口味」里恢复');
                        },
                      ),
                  ],
                  if ((removablePlaylist != null || removablePlaylistId != null) &&
                      !song.isLocal)
                    _MobileActionTile(
                      icon: CupertinoIcons.trash,
                      label: '从当前歌单移除',
                      onTap: () async {
                        Navigator.of(sheetCtx).pop();
                        final res = removablePlaylist != null
                            ? await ref
                                .read(authProvider.notifier)
                                .removeSongFromPlaylistItem(
                                  removablePlaylist,
                                  song,
                                )
                            : await ref
                                .read(authProvider.notifier)
                                .removeSongFromPlaylist(
                                  removablePlaylistId!,
                                  song.id,
                                );
                        toast(res.message);
                      },
                    ),
                  if (isLocalList && onRemoveLocal != null)
                    _MobileActionTile(
                      icon: CupertinoIcons.trash,
                      label: '从本地列表移除',
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onRemoveLocal();
                      },
                    ),
                  if (onRemoveFromCloud != null)
                    _MobileActionTile(
                      icon: CupertinoIcons.trash,
                      label: '从云盘移除',
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        onRemoveFromCloud();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// What the sleep timer is doing, at the end of its row in the menu.
class _SleepTimerState extends ConsumerWidget {
  const _SleepTimerState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final (remaining, waiting) = ref.watch(
      settingsProvider.select(
        (s) => (s.sleepTimerRemaining, s.sleepAfterCurrentTrack),
      ),
    );
    final active = remaining != null || waiting;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          remaining != null
              ? formatSleepCountdown(remaining)
              : (waiting ? '播完这首' : '未开启'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? p.accent : p.textTertiary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Icon(CupertinoIcons.chevron_right, size: 14, color: p.textTertiary),
      ],
    );
  }
}

class _MobileActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;
  final VoidCallback onTap;

  const _MobileActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: Icon(icon, size: 19, color: p.accent),
        title: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: p.textPrimary,
          ),
        ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

enum _SubmenuType { none, artists, downloadQuality, addToPlaylist }

class _SongContextMenuOverlay extends StatefulWidget {
  final BuildContext hostContext;
  final WidgetRef ref;
  final Offset anchor;
  final SongItem song;
  final int? removablePlaylistId;
  final PlaylistItem? removablePlaylist;
  final bool isLocalList;
  final VoidCallback? onRemoveLocal;
  final VoidCallback? onRemoveFromCloud;
  final VoidCallback onDismiss;

  const _SongContextMenuOverlay({
    required this.hostContext,
    required this.ref,
    required this.anchor,
    required this.song,
    required this.removablePlaylistId,
    this.removablePlaylist,
    required this.isLocalList,
    required this.onRemoveLocal,
    required this.onRemoveFromCloud,
    required this.onDismiss,
  });

  @override
  State<_SongContextMenuOverlay> createState() =>
      _SongContextMenuOverlayState();
}

class _SongContextMenuOverlayState extends State<_SongContextMenuOverlay> {
  static const double _menuWidth = 230;
  static const double _submenuWidth = 216;

  _SubmenuType _submenu = _SubmenuType.none;
  double _submenuTopOffset = 140;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (msg.isEmpty) return;
    if (widget.hostContext.mounted) {
      showAppToast(widget.hostContext, msg);
    }
  }

  Future<void> _download({AudioQuality? quality}) async {
    widget.onDismiss();
    _toast('开始下载「${widget.song.name}」...');
    final res = await widget.ref
        .read(localMusicProvider.notifier)
        .downloadSong(widget.song, quality: quality);
    _toast(res.message);
  }

  Future<void> _promptCreateAndAddPlaylist() async {
    final auth = widget.ref.read(authProvider);
    widget.onDismiss();
    final targetPlatform = widget.song.platform == MusicPlatform.kugou
        ? (auth.isPlatformLoggedIn(MusicPlatform.netease)
            ? MusicPlatform.netease
            : (auth.loggedInPlatforms.isNotEmpty
                ? auth.loggedInPlatforms.first
                : MusicPlatform.netease))
        : widget.song.platform;
    if (!auth.isPlatformLoggedIn(targetPlatform)) {
      if (widget.hostContext.mounted) {
        await showDialog<bool>(
          context: widget.hostContext,
          builder: (_) => LoginDialog(initialPlatform: targetPlatform),
        );
      }
      return;
    }
    if (!widget.hostContext.mounted) return;
    final name = await showCreatePlaylistDialog(widget.hostContext);
    if (name == null || name.trim().isEmpty) return;
    final created = await widget.ref
        .read(authProvider.notifier)
        .createPlaylist(name, platform: targetPlatform);
    if (!created.ok || created.playlist == null) {
      _toast(created.message);
      return;
    }
    final added = await widget.ref
        .read(authProvider.notifier)
        .addSongToPlaylistItem(created.playlist!, widget.song);
    _toast(added.message);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.hostContext.palette;
    final screen = MediaQuery.sizeOf(context);
    final auth = widget.ref.read(authProvider);
    final localNotifier = widget.ref.read(localMusicProvider.notifier);
    final playerState = widget.ref.read(playerProvider);

    final isLiked = auth.isSongLiked(widget.song);
    final downloadedPath = localNotifier.getDownloadedFilePath(
          widget.song.id,
          uniqueKey: widget.song.uniqueKey,
        ) ??
        (widget.song.isLocal ? widget.song.localPath : null);
    final isDownloaded = downloadedPath != null;

    final validArtists = widget.song.artists.where((a) => a.hasIdentity).toList();
    final canOpenAlbum = !widget.song.isLocal && widget.song.album.hasIdentity;
    final canOpenArtist = !widget.song.isLocal && validArtists.isNotEmpty;
    final estimatedHeight = widget.song.isLocal ? 255.0 : 426.0;
    final menuLeft = widget.anchor.dx + _menuWidth + 12 > screen.width
        ? (widget.anchor.dx - _menuWidth).clamp(8.0, screen.width - _menuWidth - 8)
        : widget.anchor.dx.clamp(8.0, screen.width - _menuWidth - 8);
    final menuTop = widget.anchor.dy + estimatedHeight > screen.height
        ? (screen.height - estimatedHeight - 12).clamp(8.0, screen.height - 100)
        : widget.anchor.dy.clamp(8.0, screen.height - 100);

    final openSubmenuLeft = menuLeft + _menuWidth + _submenuWidth + 10 > screen.width;
    final submenuLeft = openSubmenuLeft
        ? (menuLeft - _submenuWidth - 6).clamp(8.0, screen.width - _submenuWidth - 8)
        : (menuLeft + _menuWidth + 6);
    final submenuTop = (menuTop + _submenuTopOffset)
        .clamp(8.0, (screen.height - 280).clamp(8.0, screen.height - 40));

    final playlists =
        _collectWritablePlaylistsForMenu(auth, widget.song.platform);

    return KeyboardListener(
      focusNode: _focusNode,
      onKeyEvent: (event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onDismiss();
        }
      },
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: widget.onDismiss,
                onSecondaryTapDown: (_) => widget.onDismiss(),
              ),
            ),
            Positioned(
              left: menuLeft,
              top: menuTop,
              width: _menuWidth,
              child: _MenuSurface(
                accent: p.accent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                      child: Text(
                        '${widget.song.name} · ${widget.song.artistNames}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ),
                    ),
                    const _MenuDivider(),
                    _ContextMenuTile(
                      icon: CupertinoIcons.play_fill,
                      label: '立即播放',
                      onHover: () =>
                          setState(() => _submenu = _SubmenuType.none),
                      onTap: () {
                        widget.onDismiss();
                        unawaited(
                          widget.ref
                              .read(playerProvider.notifier)
                              .playSong(widget.song),
                        );
                      },
                    ),
                    _ContextMenuTile(
                      icon: CupertinoIcons.forward_end_fill,
                      label: '下一首播放',
                      onHover: () =>
                          setState(() => _submenu = _SubmenuType.none),
                      onTap: () async {
                        widget.onDismiss();
                        final msg = await widget.ref
                            .read(playerProvider.notifier)
                            .playNext(widget.song);
                        _toast(msg);
                      },
                    ),
                    _ContextMenuTile(
                      icon: CupertinoIcons.text_badge_plus,
                      label: '添加到播放列表',
                      onHover: () =>
                          setState(() => _submenu = _SubmenuType.none),
                      onTap: () async {
                        widget.onDismiss();
                        final msg = await widget.ref
                            .read(playerProvider.notifier)
                            .addToQueue(widget.song);
                        _toast(msg);
                      },
                    ),
                    if (!widget.song.isLocal) ...[
                      if (canOpenAlbum || canOpenArtist) const _MenuDivider(),
                      if (canOpenAlbum)
                        _ContextMenuTile(
                          icon: CupertinoIcons.music_albums,
                          label: '专辑 · ${widget.song.album.name}',
                          onHover: () =>
                              setState(() => _submenu = _SubmenuType.none),
                          onTap: () {
                            widget.onDismiss();
                            widget.ref
                                .read(navigationProvider.notifier)
                                .openAlbumItem(widget.song.album);
                          },
                        ),
                      if (canOpenArtist)
                        _ContextMenuTile(
                          icon: CupertinoIcons.person_crop_circle,
                          label: '艺人 · ${widget.song.artistNames}',
                          hasSubmenu: validArtists.length > 1,
                          isSubmenuOpen: _submenu == _SubmenuType.artists,
                          onHover: () => setState(() {
                            _submenu = validArtists.length > 1
                                ? _SubmenuType.artists
                                : _SubmenuType.none;
                            _submenuTopOffset = canOpenAlbum ? 186 : 152;
                          }),
                          onTap: () {
                            if (validArtists.length == 1) {
                              widget.onDismiss();
                              widget.ref
                                  .read(navigationProvider.notifier)
                                  .openArtistItem(validArtists.first);
                            } else {
                              setState(() {
                                _submenu = _SubmenuType.artists;
                                _submenuTopOffset = canOpenAlbum ? 186 : 152;
                              });
                            }
                          },
                        ),
                      const _MenuDivider(),
                      _ContextMenuTile(
                        icon: isDownloaded
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.arrow_down_circle,
                        label: isDownloaded
                            ? '已下载（打开位置）'
                            : '下载到本地 (${playerState.preferredQuality.label})',
                        onHover: () =>
                            setState(() => _submenu = _SubmenuType.none),
                        onTap: () async {
                          if (isDownloaded) {
                            widget.onDismiss();
                            await WindowsSystemService.revealFile(downloadedPath);
                          } else {
                            await _download();
                          }
                        },
                      ),
                      _ContextMenuTile(
                        icon: CupertinoIcons.slider_horizontal_3,
                        label: '选择音质下载',
                        hasSubmenu: true,
                        isSubmenuOpen: _submenu == _SubmenuType.downloadQuality,
                        onHover: () => setState(() {
                          _submenu = _SubmenuType.downloadQuality;
                          _submenuTopOffset = 226;
                        }),
                        onTap: () => setState(() {
                          _submenu = _SubmenuType.downloadQuality;
                          _submenuTopOffset = 226;
                        }),
                      ),
                      _ContextMenuTile(
                        icon: CupertinoIcons.folder_badge_plus,
                        label: '添加到歌单',
                        hasSubmenu: true,
                        isSubmenuOpen: _submenu == _SubmenuType.addToPlaylist,
                        onHover: () => setState(() {
                          _submenu = _SubmenuType.addToPlaylist;
                          _submenuTopOffset = 260;
                        }),
                        onTap: () => setState(() {
                          _submenu = _SubmenuType.addToPlaylist;
                          _submenuTopOffset = 260;
                        }),
                      ),
                      const _MenuDivider(),
                      _ContextMenuTile(
                        icon: isLiked
                            ? CupertinoIcons.heart_slash
                            : CupertinoIcons.heart_fill,
                        label: isLiked
                            ? '从${widget.song.platform.shortLabel}「我喜欢的音乐」移除'
                            : '添加到${widget.song.platform.shortLabel}「我喜欢的音乐」',
                        onHover: () =>
                            setState(() => _submenu = _SubmenuType.none),
                        onTap: () async {
                          widget.onDismiss();
                          if (!auth.isPlatformLoggedIn(widget.song.platform)) {
                            if (widget.hostContext.mounted) {
                              await showDialog<bool>(
                                context: widget.hostContext,
                                builder: (_) => LoginDialog(
                                  initialPlatform: widget.song.platform,
                                ),
                              );
                            }
                            return;
                          }
                          final res = await widget.ref
                              .read(authProvider.notifier)
                              .toggleLikeSong(widget.song);
                          _toast(res.message);
                        },
                      ),
                    ],
                    if ((widget.removablePlaylist != null ||
                            widget.removablePlaylistId != null) &&
                        !widget.song.isLocal) ...[
                      _ContextMenuTile(
                        icon: CupertinoIcons.trash,
                        label: '从当前歌单移除',
                        onHover: () =>
                            setState(() => _submenu = _SubmenuType.none),
                        onTap: () async {
                          widget.onDismiss();
                          final res = widget.removablePlaylist != null
                              ? await widget.ref
                                  .read(authProvider.notifier)
                                  .removeSongFromPlaylistItem(
                                    widget.removablePlaylist!,
                                    widget.song,
                                  )
                              : await widget.ref
                                  .read(authProvider.notifier)
                                  .removeSongFromPlaylist(
                                    widget.removablePlaylistId!,
                                    widget.song.id,
                                  );
                          _toast(res.message);
                        },
                      ),
                    ],
                    if (widget.isLocalList && downloadedPath != null) ...[
                      const _MenuDivider(),
                      _ContextMenuTile(
                        icon: CupertinoIcons.folder,
                        label: '打开文件所在位置',
                        onHover: () =>
                            setState(() => _submenu = _SubmenuType.none),
                        onTap: () async {
                          widget.onDismiss();
                          await WindowsSystemService.revealFile(downloadedPath);
                        },
                      ),
                      if (widget.onRemoveLocal != null)
                        _ContextMenuTile(
                          icon: CupertinoIcons.trash,
                          label: '从列表移除',
                          onHover: () =>
                              setState(() => _submenu = _SubmenuType.none),
                          onTap: () {
                            widget.onDismiss();
                            widget.onRemoveLocal!();
                          },
                        ),
                    ],
                    if (widget.onRemoveFromCloud != null)
                      _ContextMenuTile(
                        icon: CupertinoIcons.trash,
                        label: '从云盘移除',
                        onHover: () =>
                            setState(() => _submenu = _SubmenuType.none),
                        onTap: () {
                          widget.onDismiss();
                          widget.onRemoveFromCloud!();
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (_submenu == _SubmenuType.artists && validArtists.length > 1)
              Positioned(
                left: submenuLeft,
                top: submenuTop,
                width: _submenuWidth,
                child: _MenuSurface(
                  accent: p.accent,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final artist in validArtists)
                            _ContextMenuTile(
                              icon: CupertinoIcons.person_fill,
                              label: artist.name,
                              onTap: () {
                                widget.onDismiss();
                                widget.ref
                                    .read(navigationProvider.notifier)
                                    .openArtistItem(artist);
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_submenu == _SubmenuType.downloadQuality)
              Positioned(
                left: submenuLeft,
                top: submenuTop,
                width: _submenuWidth,
                child: _MenuSurface(
                  accent: p.accent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final q in AudioQuality.values.reversed)
                        _ContextMenuTile(
                          icon: CupertinoIcons.arrow_down_to_line,
                          label: '${q.label} · ${q.subtitle}',
                          onTap: () => unawaited(_download(quality: q)),
                        ),
                    ],
                  ),
                ),
              ),
            if (_submenu == _SubmenuType.addToPlaylist)
              Positioned(
                left: submenuLeft,
                top: submenuTop,
                width: _submenuWidth,
                child: _MenuSurface(
                  accent: p.accent,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!auth.isLoggedIn)
                            _ContextMenuTile(
                              icon: CupertinoIcons.person_crop_circle,
                              label: '请先登录网易云账号',
                              onTap: () async {
                                widget.onDismiss();
                                if (widget.hostContext.mounted) {
                                  await showDialog<bool>(
                                    context: widget.hostContext,
                                    builder: (_) => const LoginDialog(),
                                  );
                                }
                              },
                            )
                          else ...[
                            _ContextMenuTile(
                              icon: CupertinoIcons.plus_circle,
                              label: '新建歌单并添加...',
                              onTap: () => unawaited(_promptCreateAndAddPlaylist()),
                            ),
                            if (playlists.isNotEmpty) const _MenuDivider(),
                            for (final pl in playlists)
                              _ContextMenuTile(
                                icon: CupertinoIcons.music_note_list,
                                label: pl.platform == widget.song.platform
                                    ? '[${pl.platform.code}] ${pl.name}'
                                    : '[${pl.platform.code}] ${pl.name} · 匹配平替',
                                onTap: () async {
                                  widget.onDismiss();
                                  if (pl.platform != widget.song.platform) {
                                    _toast(
                                      '正在${pl.platform.shortLabel}匹配「${widget.song.name}」...',
                                    );
                                  }
                                  final res = await widget.ref
                                      .read(authProvider.notifier)
                                      .addSongToPlaylistItem(pl, widget.song);
                                  _toast(res.message);
                                },
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MenuSurface extends StatelessWidget {
  final Color accent;
  final Widget child;

  const _MenuSurface({required this.accent, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
      child: Container(
        height: 1,
        color: Colors.white.withValues(alpha: 0.2),
      ),
    );
  }
}

class _ContextMenuTile extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool hasSubmenu;
  final bool isSubmenuOpen;
  final VoidCallback? onHover;
  final VoidCallback onTap;

  const _ContextMenuTile({
    required this.icon,
    required this.label,
    this.hasSubmenu = false,
    this.isSubmenuOpen = false,
    this.onHover,
    required this.onTap,
  });

  @override
  State<_ContextMenuTile> createState() => _ContextMenuTileState();
}

class _ContextMenuTileState extends State<_ContextMenuTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _hovered || widget.isSubmenuOpen;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHover?.call();
      },
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 34,
          margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: highlighted
                ? Colors.white.withValues(alpha: 0.2)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 14, color: Colors.white),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
              if (widget.hasSubmenu)
                const Icon(
                  CupertinoIcons.chevron_right,
                  size: 13,
                  color: Colors.white,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Theme-accent dialog to prompt for a new playlist name.
Future<String?> showCreatePlaylistDialog(
  BuildContext context, {
  String initialName = '',
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _CreatePlaylistDialog(initialName: initialName),
    );

class _CreatePlaylistDialog extends StatefulWidget {
  final String initialName;

  const _CreatePlaylistDialog({required this.initialName});

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  // Owned by the dialog: it is still needed while the dialog fades out.
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color),
        );
    return AlertDialog(
      backgroundColor: ThemePalette.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text(
        '新建歌单',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      ),
      content: TextField(
        controller: _name,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        cursorColor: Colors.white,
        decoration: InputDecoration(
          hintText: '输入歌单名称',
          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
          filled: true,
          fillColor: Colors.black.withValues(alpha: 0.22),
          border: border(Colors.transparent),
          enabledBorder: border(Colors.transparent),
          focusedBorder: border(Colors.white.withValues(alpha: 0.5)),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: Colors.white.withValues(alpha: 0.8),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            backgroundColor: context.palette.accent,
            foregroundColor: Colors.white,
          ),
          child: const Text('创建', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}
