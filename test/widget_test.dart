import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lumen_music/core/api/music_platform_service.dart';
import 'package:lumen_music/core/api/netease_client.dart';
import 'package:lumen_music/core/api/qq_music_client.dart';
import 'package:lumen_music/core/audio/local_tag_parser.dart';
import 'package:lumen_music/core/audio/windows_mpv_player.dart';
import 'package:lumen_music/core/auth/web_login_helper.dart';
import 'package:lumen_music/core/crypto/kugou_crypto.dart';
import 'package:lumen_music/core/crypto/qq_sign.dart';
import 'package:lumen_music/core/system/app_paths.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/models/settings_models.dart';
import 'package:lumen_music/providers/auth_provider.dart';
import 'package:lumen_music/providers/library_provider.dart';
import 'package:lumen_music/providers/navigation_provider.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/providers/queue_source.dart';
import 'package:lumen_music/providers/recommend_provider.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/theme/phone_text_scale.dart';
import 'package:lumen_music/ui/pages/artist_detail_page.dart';
import 'package:lumen_music/ui/pages/cloud_drive_page.dart';
import 'package:lumen_music/ui/pages/login_dialog.dart';
import 'package:lumen_music/ui/pages/lyrics_overlay.dart';
import 'package:lumen_music/ui/pages/mobile_library_home_page.dart';
import 'package:lumen_music/ui/pages/playlist_detail_page.dart';
import 'package:lumen_music/ui/pages/search_page.dart';
import 'package:lumen_music/ui/pages/settings_page.dart';
import 'package:lumen_music/ui/shell/desktop_shell.dart';
import 'package:lumen_music/ui/shell/mobile_shell.dart';
import 'package:lumen_music/ui/widgets/album_art.dart';
import 'package:lumen_music/ui/widgets/platform_badge.dart';
import 'package:lumen_music/ui/widgets/playlist_card.dart';
import 'package:lumen_music/ui/widgets/queue_drawer.dart';
import 'package:lumen_music/ui/widgets/song_swiper.dart';
import 'package:lumen_music/ui/widgets/smooth_page_switcher.dart';
import 'package:lumen_music/ui/widgets/song_row.dart';

class _DirectHttpOverrides extends HttpOverrides {}

/// Keeps the home page from asking the music platforms.
_offlineRecommendations({
  List<SongItem> songs = const [],
  List<PlaylistItem> playlists = const [],
}) =>
    [
      tasteSongsProvider.overrideWith((ref, taste) async => songs),
      tastePlaylistsProvider.overrideWith((ref, taste) async => playlists),
    ];

class _StubPlayerNotifier extends PlayerNotifier {
  List<SongItem>? lastPlayedQueue;

  @override
  PlayerState build() => const PlayerState(
        queue: [
          SongItem(
            id: 1,
            name: 'Mobile Sample Track',
            artists: [ArtistItem(id: 10, name: 'Sample Artist')],
            album: AlbumItem(id: 20, name: 'Sample Album', picUrl: ''),
            duration: Duration(minutes: 3, seconds: 45),
          ),
        ],
        currentIndex: 0,
        isPlaying: true,
        actualQualityLabel: '无损 FLAC',
      );

  @override
  Future<void> playQueue(
    List<SongItem> songs, {
    int initialIndex = 0,
    QueueSource? source,
  }) async {
    lastPlayedQueue = songs;
    state = state.copyWith(
      queue: songs,
      currentIndex: initialIndex,
      isPlaying: true,
    );
  }
}

class _StubAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        sessions: {
          MusicPlatform.netease: PlatformAccountSession(
            platform: MusicPlatform.netease,
            user: UserProfile(
              userId: 42,
              nickname: 'DemoUser',
              avatarUrl: '',
            ),
            playlists: [
              PlaylistItem(
                id: 999,
                name: 'Demo喜欢的音乐',
                coverImgUrl: '',
                creatorUserId: 42,
                creatorName: 'DemoUser',
                specialType: 5,
                trackCount: 368,
              ),
            ],
          ),
        },
        isLoading: false,
      );
}

class _MultiPlatformAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        sessions: {
          MusicPlatform.netease: PlatformAccountSession(
            platform: MusicPlatform.netease,
            user: UserProfile(
              userId: 42,
              nickname: 'DemoUserW',
              avatarUrl: '',
              platform: MusicPlatform.netease,
            ),
            playlists: [
              PlaylistItem(
                id: 999,
                name: 'W喜欢的音乐',
                coverImgUrl: '',
                creatorUserId: 42,
                creatorName: 'DemoUserW',
                specialType: 5,
                trackCount: 120,
                platform: MusicPlatform.netease,
              ),
              PlaylistItem(
                id: 1002,
                name: 'W自建歌单',
                coverImgUrl: '',
                creatorUserId: 42,
                creatorName: 'DemoUserW',
                trackCount: 18,
                platform: MusicPlatform.netease,
              ),
            ],
            likedSongKeys: {'W:101'},
          ),
          MusicPlatform.qq: PlatformAccountSession(
            platform: MusicPlatform.qq,
            user: UserProfile(
              userId: 778899,
              nickname: 'DemoUserQ',
              avatarUrl: '',
              platform: MusicPlatform.qq,
            ),
            playlists: [
              PlaylistItem(
                id: 888001,
                dirId: 201,
                name: 'Q我喜欢',
                coverImgUrl: '',
                creatorUserId: 778899,
                creatorName: 'DemoUserQ',
                trackCount: 64,
                isLikedPlaylist: true,
                platform: MusicPlatform.qq,
              ),
              PlaylistItem(
                id: 888002,
                dirId: 2,
                name: 'QQ精选歌单',
                coverImgUrl: '',
                creatorUserId: 778899,
                creatorName: 'DemoUserQ',
                trackCount: 25,
                platform: MusicPlatform.qq,
              ),
            ],
            likedSongKeys: {'Q:0039MnYb0qxYhV'},
          ),
        },
        isLoading: false,
      );
}

/// The bar at the bottom has the artist on the same line.
Finder _miniPlayerSong(String name) => find.descendant(
      of: find.byType(SongSwiper),
      matching: find.textContaining(name),
    );

void main() {
  test('LyricLine.parseLrc parses timestamps and translations', () {
    const lrc = '[00:01.50]First line\n[00:12.00]Second line';
    const tlyric = '[00:01.50]第一行\n[00:12.00]第二行';
    final lines = LyricLine.parseLrc(lrc, tlyric: tlyric);

    expect(lines.length, 2);
    expect(lines[0].text, 'First line');
    expect(lines[0].translation, '第一行');
    expect(lines[0].timestamp, const Duration(milliseconds: 1500));
    expect(lines[1].text, 'Second line');
    expect(lines[1].translation, '第二行');
  });

  test('ShortcutBinding serializes and computes Win32 modifiers', () {
    final defaults = ShortcutBinding.defaultBindings();
    final playPause = defaults[ShortcutAction.playPause]!;

    expect(playPause.displayText, 'Ctrl + Alt + Space');
    expect(playPause.winVkCode, 0x20);
    // MOD_CONTROL (0x2) | MOD_ALT (0x1) | MOD_NOREPEAT (0x4000)
    expect(playPause.winModifiers, 0x4003);

    final roundTrip = ShortcutBinding.fromJson(playPause.toJson());
    expect(roundTrip, playPause);

    final mapped = ShortcutBinding.mapLogicalKey(LogicalKeyboardKey.keyK);
    expect(mapped?.vk, 0x4B);
    expect(mapped?.label, 'K');
  });

  test('ThemePalette propagates custom accent in light and dark modes', () {
    const customBlue = Color(0xFF0A84FF);
    final light = ThemePalette.light(customBlue);
    final dark = ThemePalette.dark(customBlue);

    expect(light.isDark, isFalse);
    expect(dark.isDark, isTrue);
    expect(light.accent, customBlue);
    expect(dark.accent, customBlue);
    expect(light.windowBg, const Color(0xFFFFFFFF));
    expect(dark.windowBg, const Color(0xFF1A1A1C));
  });

  test('LocalTagParser identifies audio extensions and SongItem round-trips', () {
    expect(LocalTagParser.isSupportedAudioFile(r'D:\Music\test.flac'), isTrue);
    expect(LocalTagParser.isSupportedAudioFile(r'D:\Music\test.MP3'), isTrue);
    expect(LocalTagParser.isSupportedAudioFile(r'D:\Music\cover.jpg'), isFalse);

    final idA = LocalTagParser.stableLocalSongId(r'D:\Music\A.flac');
    final idB = LocalTagParser.stableLocalSongId(r'd:\music\a.flac');
    expect(idA, isNegative);
    expect(idA, equals(idB));

    const song = SongItem(
      id: -42,
      name: 'Sample',
      artists: [ArtistItem(id: 0, name: 'Artist')],
      album: AlbumItem(id: 0, name: 'Album', picUrl: ''),
      duration: Duration(seconds: 125),
      localPath: r'D:\Music\Sample.flac',
    );
    final restored = SongItem.fromJson(song.toJson());
    expect(restored.id, -42);
    expect(restored.isLocal, isTrue);
    expect(restored.localPath, r'D:\Music\Sample.flac');
    expect(restored.duration, const Duration(seconds: 125));
  });

  test('NeteaseNetworkImage replaces Dart UA cleanly and falls back on non-200', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final recordedHeaders = <String, List<String>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        recordedHeaders['user-agent'] = req.headers['user-agent'] ?? const [];
        recordedHeaders['referer'] = req.headers['referer'] ?? const [];
        if (req.uri.queryParameters['param'] == '356y356') {
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.add(<int>[0xFF, 0xD8, 0xFF, 0xE0]);
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}/cover.jpg';
      final bytes = await NeteaseNetworkImage.fetchImageBytes(
        '$base?param=356y356',
        fallbackUrl: base,
      );

      expect(bytes, equals(<int>[0xFF, 0xD8, 0xFF, 0xE0]));
      expect(recordedHeaders['referer'], equals(['https://music.163.com/']));
      expect(recordedHeaders['user-agent'], hasLength(1));
      expect(recordedHeaders['user-agent']!.single, startsWith('Mozilla/5.0'));
      expect(recordedHeaders['user-agent']!.single, isNot(contains('Dart/')));
    }, _DirectHttpOverrides());
  });

  test('AlbumItem.fromJson parses subscribed album metadata cleanly', () {
    final album = AlbumItem.fromJson({
      'id': 150498387,
      'name': 'PUDDLE',
      'picUrl': 'http://p3.music.126.net/sample.jpg',
      'size': 5,
      'publishTime': 1661702400000,
      'company': 'himeuzu',
      'briefDesc': 'Short album bio',
      'artists': [
        {'id': 53842778, 'name': 'ヒメウズ（himeuzu）'},
      ],
    });

    expect(album.id, 150498387);
    expect(album.name, 'PUDDLE');
    expect(album.picUrl, 'https://p3.music.126.net/sample.jpg');
    expect(album.artistName, 'ヒメウズ（himeuzu）');
    expect(album.trackCount, 5);
    expect(album.publishYear, '2022');
    expect(album.description, 'Short album bio');
    expect(album.company, 'himeuzu');
  });

  for (final fontScale in [1.0, 1.5]) {
  testWidgets('MobileShell renders iOS tabs, mini-player, library and search without '
      'overflow at font size $fontScale',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = fontScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._offlineRecommendations(),
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          listenNowProvider.overrideWith(
            (ref) async => const ListenNowData(
              personalizedPlaylists: [
                PlaylistItem(
                  id: 1,
                  name: '推荐歌单 1',
                  coverImgUrl: '',
                  creatorName: '创建者 1',
                ),
                PlaylistItem(
                  id: 2,
                  name: '推荐歌单 2',
                  coverImgUrl: '',
                  creatorName: '创建者 2',
                ),
                PlaylistItem(
                  id: 3,
                  name: '推荐歌单 3',
                  coverImgUrl: '',
                  creatorName: '创建者 3',
                ),
                PlaylistItem(
                  id: 4,
                  name: '推荐歌单 4',
                  coverImgUrl: '',
                  creatorName: '创建者 4',
                ),
                PlaylistItem(
                  id: 5,
                  name: '推荐歌单 5',
                  coverImgUrl: '',
                  creatorName: '创建者 5',
                ),
              ],
              dailySongs: [
                SongItem(
                  id: 101,
                  name: '每日推荐歌曲',
                  artists: [ArtistItem(id: 1, name: '歌手 A')],
                  album: AlbumItem(id: 2, name: '专辑 A', picUrl: ''),
                  duration: Duration(minutes: 4),
                ),
              ],
            ),
          ),
          topListsProvider.overrideWith(
            (ref) async => const [
              PlaylistItem(id: 11, name: '飙升榜', coverImgUrl: ''),
              PlaylistItem(id: 12, name: '新歌榜', coverImgUrl: ''),
            ],
          ),
          platformHotSearchProvider.overrideWith(
            (ref, plat) async => [
              HotSearchItem(
                keyword: '${plat.shortLabel}热歌测试',
                platform: plat,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          builder: (context, child) => PhoneTextScale(child: child!),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('主页'), findsNWidgets(2));
    expect(find.text('新发现'), findsOneWidget);
    expect(find.text('资料库'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    expect(_miniPlayerSong('Mobile Sample Track'), findsOneWidget);

    // Two whole cards, and a piece of the third that invites to scroll.
    await tester.scrollUntilVisible(find.text('推荐歌单 1'), 200,
        scrollable: find.byType(Scrollable).first);
    final thirdCardBox = tester.getRect(find.byType(PlaylistCard).at(2));
    expect(thirdCardBox.width, inInclusiveRange(140, 172));
    expect(thirdCardBox.left, lessThan(390 - 20));
    expect(thirdCardBox.right, greaterThan(390));

    await tester.tap(find.text('资料库').last);
    await tester.pumpAndSettle();
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('我创建的歌单'), findsOneWidget);
    expect(find.text('我收藏的歌单'), findsOneWidget);
    expect(find.text('我收藏的专辑'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('本地音乐'), findsOneWidget);
    expect(find.text('我的云盘'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('我的云盘')).dy,
      greaterThan(tester.getTopLeft(find.text('本地音乐')).dy),
    );

    await tester.tap(find.text('我收藏的专辑'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回'), findsOneWidget);

    await tester.tap(find.text('搜索').last);
    await tester.pumpAndSettle();
    expect(find.text('官方热搜榜'), findsOneWidget);

    await tester.tap(find.text('新发现').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(find.text('飙升榜'), findsOneWidget);

    await tester.tap(_miniPlayerSong('Mobile Sample Track'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final openingTop = tester.getTopLeft(find.byType(LyricsOverlay)).dy;
    expect(openingTop, greaterThan(0));
    expect(openingTop, lessThan(844));

    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(LyricsOverlay)).dy, closeTo(0, 0.5));
    expect(
      find.descendant(
        of: find.byType(LyricsOverlay),
        matching: find.text('Sample Artist'),
      ),
      findsOneWidget,
    );
    expect(find.text('无损 FLAC'), findsOneWidget);

    await tester.tap(find.byTooltip('显示歌词'));
    await tester.pumpAndSettle();
    expect(find.text('暂无歌词'), findsOneWidget);

    await tester.tap(find.byTooltip('待播清单'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsOverlay), findsOneWidget);
    expect(find.byType(QueueDrawer), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(QueueDrawer)).dy,
      greaterThan(tester.getTopLeft(find.byType(LyricsOverlay)).dy),
    );

    // Next to the sheet is the way out of it.
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(find.byType(QueueDrawer), findsNothing);
    expect(find.byType(LyricsOverlay), findsOneWidget);

    await tester.tap(find.byTooltip('收起播放页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final closingTop = tester.getTopLeft(find.byType(LyricsOverlay)).dy;
    expect(closingTop, greaterThan(0));
    expect(closingTop, lessThan(844));

    await tester.pumpAndSettle();
    expect(find.byType(LyricsOverlay), findsNothing);
  });
  }

  testWidgets('MobileShell supports double-tap shortcuts, 2-column browse and compact window',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final stubPlayer = _StubPlayerNotifier();
    const dailySong = SongItem(
      id: 101,
      name: '每日推荐测试曲目',
      artists: [ArtistItem(id: 1, name: '歌手 A')],
      album: AlbumItem(id: 2, name: '专辑 A', picUrl: ''),
      duration: Duration(minutes: 4),
    );
    const favPlaylist = PlaylistItem(
      id: 999,
      name: 'Demo喜欢的音乐',
      coverImgUrl: '',
      creatorUserId: 42,
      creatorName: 'DemoUser',
      specialType: 5,
      trackCount: 1,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._offlineRecommendations(),
          playerProvider.overrideWith(() => stubPlayer),
          authProvider.overrideWith(_StubAuthNotifier.new),
          listenNowProvider.overrideWith(
            (ref) async => const ListenNowData(
              personalizedPlaylists: [
                PlaylistItem(id: 1, name: '歌单 1', coverImgUrl: ''),
              ],
              dailySongs: [dailySong],
            ),
          ),
          topListsProvider.overrideWith(
            (ref) async => const [
              PlaylistItem(id: 11, name: '飙升榜', coverImgUrl: ''),
              PlaylistItem(id: 12, name: '新歌榜', coverImgUrl: ''),
              PlaylistItem(id: 13, name: '原创榜', coverImgUrl: ''),
              PlaylistItem(id: 14, name: '热歌榜', coverImgUrl: ''),
            ],
          ),
          playlistDetailProvider.overrideWith(
            (ref, playlistId) async => const PlaylistDetailResult(
              playlist: favPlaylist,
              tracks: [dailySong],
            ),
          ),
          platformHotSearchProvider.overrideWith(
            (ref, plat) async => [
              HotSearchItem(keyword: '${plat.shortLabel}热歌', platform: plat),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Browse renders 2 columns per row cleanly on 390dp width.
    await tester.tap(find.text('新发现').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    final card1 = tester.getRect(find.byType(PlaylistCard).at(0));
    final card2 = tester.getRect(find.byType(PlaylistCard).at(1));
    expect(card1.top, closeTo(card2.top, 0.5));
    expect(card2.right, closeTo(390 - 16, 1));

    // Double-tap "搜索" navigates to Search and focuses the search bar.
    await tester.tap(find.text('搜索').last);
    await tester.pump();
    await tester.tap(find.text('搜索').last);
    await tester.pumpAndSettle();
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.focusNode?.hasFocus, isTrue);

    // Double-tap "资料库" jumps straight into "我喜欢的音乐" playlist detail.
    await tester.tap(find.text('资料库').last);
    await tester.pump();
    await tester.tap(find.text('资料库').last);
    await tester.pumpAndSettle();
    expect(find.text('Demo喜欢的音乐'), findsOneWidget);

    // Double-tap "主页" starts playing daily recommended songs.
    await tester.tap(find.text('主页').last);
    await tester.pump();
    await tester.tap(find.text('主页').last);
    await tester.pumpAndSettle();
    expect(stubPlayer.lastPlayedQueue, equals(const [dailySong]));

    // Simulate Xiaomi HyperOS compact freeform floating window (300x450).
    tester.view.physicalSize = const Size(300, 450);
    await tester.pumpAndSettle();
    await tester.tap(_miniPlayerSong('每日推荐测试曲目'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Artist/Album menus, intros, search results and player artist tap navigate cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const sampleArtist = ArtistItem(
      id: 10,
      name: 'Sample Artist',
      briefDesc: '这是歌手简介摘要文本。',
      alias: ['示例别名'],
      musicSize: 120,
      albumSize: 8,
    );
    const sampleAlbum = AlbumItem(
      id: 20,
      name: 'Sample Album',
      picUrl: '',
      artistName: 'Sample Artist',
      artists: [sampleArtist],
      trackCount: 10,
      publishTimeMs: 1700000000000,
      description: '这是完整的专辑简介说明。',
      company: 'Lumen Records',
    );
    const sampleSong = SongItem(
      id: 1,
      name: 'Mobile Sample Track',
      artists: [sampleArtist],
      album: sampleAlbum,
      duration: Duration(minutes: 3, seconds: 45),
    );
    const playlist = PlaylistItem(
      id: 999,
      name: 'Demo喜欢的音乐',
      coverImgUrl: '',
      creatorUserId: 42,
      creatorName: 'DemoUser',
      specialType: 5,
      trackCount: 1,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._offlineRecommendations(),
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          authProvider.overrideWith(_StubAuthNotifier.new),
          listenNowProvider.overrideWith(
            (ref) async => const ListenNowData(
              personalizedPlaylists: [playlist],
              dailySongs: [sampleSong],
            ),
          ),
          playlistDetailProvider.overrideWith(
            (ref, id) async => const PlaylistDetailResult(
              playlist: playlist,
              tracks: [sampleSong],
            ),
          ),
          artistDetailProvider.overrideWith(
            (ref, id) async => const ArtistDetailResult(
              artist: sampleArtist,
              hotSongs: [sampleSong],
              albums: [sampleAlbum],
              introductions: [
                ArtistIntroSection(title: '主要成就', text: '代表作品广受好评'),
              ],
            ),
          ),
          albumDetailProvider.overrideWith(
            (ref, id) async => const AlbumDetailResult(
              album: sampleAlbum,
              tracks: [sampleSong],
            ),
          ),
          searchResultsProvider.overrideWith(
            (ref, q) async => const SearchResults(
              songs: [sampleSong],
              playlists: [playlist],
              artists: [sampleArtist],
              albums: [sampleAlbum],
            ),
          ),
          platformHotSearchProvider.overrideWith(
            (ref, plat) async => [
              HotSearchItem(keyword: '${plat.shortLabel}热歌', platform: plat),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Now Playing and tap the artist name directly -> jumps to ArtistDetailPage.
    await tester.tap(_miniPlayerSong('Mobile Sample Track'));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsOverlay), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(LyricsOverlay),
        matching: find.text('Sample Artist'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ArtistDetailPage), findsOneWidget);
    expect(find.text('歌手简介'), findsOneWidget);
    expect(find.text('热门歌曲'), findsOneWidget);
    expect(find.text('热门专辑'), findsOneWidget);

    // Expand full artist bio sheet.
    await tester.tap(find.text('查看详情 ›'));
    await tester.pumpAndSettle();
    expect(find.text('主要成就'), findsOneWidget);
    Navigator.of(tester.element(find.text('主要成就'))).pop();
    await tester.pumpAndSettle();

    // Open song context sheet -> navigate to AlbumDetailPage.
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == '更多操作',
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('专辑 · Sample Album'), findsOneWidget);
    expect(find.text('艺人 · Sample Artist'), findsOneWidget);
    await tester.tap(find.text('专辑 · Sample Album'));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumDetailPage), findsOneWidget);
    // A single line that opens the whole text.
    expect(find.text('这是完整的专辑简介说明。'), findsOneWidget);

    // Search shows Artist, Album, Playlist, and Song sections.
    await tester.tap(find.text('搜索').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Sample');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('艺人'), findsOneWidget);
    expect(find.text('专辑'), findsOneWidget);
    expect(find.text('相关歌单'), findsOneWidget);
    expect(find.text('单曲'), findsOneWidget);
  });

  test('CloudSongItem.fromJson handles matched and unmatched cloud tracks cleanly', () {
    final matched = CloudSongItem.fromJson({
      'songId': 1001,
      'fileName': 'track.flac',
      'fileSize': 31457280,
      'bitrate': 999,
      'addTime': 1700000000000,
      'simpleSong': {
        'id': 1001,
        'name': 'Official Cloud Track',
        'ar': [
          {'id': 11, 'name': 'Cloud Artist'},
        ],
        'al': {
          'id': 22,
          'name': 'Cloud Album',
          'picUrl': 'http://p1.music.126.net/cloud.jpg',
        },
        'dt': 210000,
        'fee': 1,
      },
    });
    expect(matched.song.id, 1001);
    expect(matched.song.name, 'Official Cloud Track');
    expect(matched.song.artistNames, 'Cloud Artist');
    expect(matched.song.album.name, 'Cloud Album');
    expect(matched.song.album.picUrl, 'https://p1.music.126.net/cloud.jpg');
    expect(matched.song.fee, 0);
    expect(matched.isMatched, isTrue);
    expect(matched.qualityBadge, '无损 · 30.0 MB');

    final unmatched = CloudSongItem.fromJson({
      'songId': 2002,
      'songName': '',
      'artist': 'Independent Singer',
      'album': '',
      'fileName': 'Private Demo.mp3',
      'fileSize': 5242880,
      'bitrate': 320,
      'simpleSong': <String, dynamic>{},
    });
    expect(unmatched.song.id, 2002);
    expect(unmatched.song.name, 'Private Demo');
    expect(unmatched.song.artistNames, 'Independent Singer');
    expect(unmatched.song.album.name, '云盘音乐');
    expect(unmatched.isMatched, isFalse);
    expect(unmatched.qualityBadge, '320k · 5.0 MB');

    const cloudData = CloudDriveData(
      count: 2,
      usedSizeBytes: 1073741824,
      maxSizeBytes: 10737418240,
      items: [],
    );
    expect(cloudData.formattedUsedSize, '1.00 GB');
    expect(cloudData.formattedMaxSize, '10.00 GB');
    expect(cloudData.usageRatio, closeTo(0.1, 0.0001));
  });

  testWidgets('CloudDrivePage renders capacity, filters, plays and navigates from Library',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final stubPlayer = _StubPlayerNotifier();
    const cloudSongA = SongItem(
      id: 301,
      name: 'Cloud Lossless Demo',
      artists: [ArtistItem(id: 1, name: 'Artist Alpha')],
      album: AlbumItem(id: 2, name: 'Album Alpha', picUrl: ''),
      duration: Duration(minutes: 4, seconds: 10),
    );
    const cloudSongB = SongItem(
      id: 302,
      name: 'Acoustic Session',
      artists: [ArtistItem(id: 0, name: 'Artist Beta')],
      album: AlbumItem(id: 0, name: '云盘音乐', picUrl: ''),
      duration: Duration(minutes: 3, seconds: 5),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._offlineRecommendations(),
          playerProvider.overrideWith(() => stubPlayer),
          authProvider.overrideWith(_StubAuthNotifier.new),
          listenNowProvider.overrideWith(
            (ref) async => const ListenNowData(
              personalizedPlaylists: [],
              dailySongs: [],
            ),
          ),
          cloudDriveByPlatformProvider.overrideWith(
            (ref, plat) async => const CloudDriveData(
              count: 2,
              usedSizeBytes: 536870912,
              maxSizeBytes: 10737418240,
              items: [
                CloudSongItem(
                  song: cloudSongA,
                  fileName: 'Cloud Lossless Demo.flac',
                  fileSize: 31457280,
                  bitrate: 999,
                ),
                CloudSongItem(
                  song: cloudSongB,
                  fileName: 'Acoustic Session.mp3',
                  fileSize: 7340032,
                  bitrate: 320,
                  isMatched: false,
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('资料库').last);
    await tester.pumpAndSettle();
    expect(find.text('我的云盘'), findsOneWidget);
    await tester.tap(find.text('我的云盘'));
    await tester.pumpAndSettle();

    expect(find.byType(CloudDrivePage), findsOneWidget);
    expect(find.text('2 首云盘歌曲'), findsOneWidget);
    expect(find.text('云盘容量：已用 512.0 MB / 10.00 GB'), findsOneWidget);
    expect(find.text('Cloud Lossless Demo'), findsOneWidget);
    expect(find.text('Acoustic Session'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Acoustic');
    await tester.pumpAndSettle();
    expect(find.text('Cloud Lossless Demo'), findsNothing);
    expect(find.text('Acoustic Session'), findsOneWidget);

    await tester.tap(find.text('播放全部'));
    await tester.pumpAndSettle();
    expect(stubPlayer.lastPlayedQueue, equals(const [cloudSongB]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsPage renders GitHub repository link and bottom disclaimer cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          authProvider.overrideWith(_StubAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const Scaffold(body: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final listFinder = find.byType(ListView);
    await tester.dragUntilVisible(
      find.text('免责声明'),
      listFinder,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();

    expect(find.text('关于与开源'), findsOneWidget);
    expect(find.text('Lumen Music v1.5.1'), findsOneWidget);
    expect(find.text('https://github.com/XIANG-z25/Lumen-Music'), findsOneWidget);
    expect(find.text('免责声明'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('免责声明')).dy,
      greaterThan(tester.getTopLeft(find.text('关于与开源')).dy),
    );

    // Cache limit presets should also be configurable on desktop SettingsPage
    await tester.dragUntilVisible(
      find.text('歌曲缓存上限'),
      listFinder,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(find.text('歌曲缓存上限'), findsOneWidget);
    expect(find.text('2 GB'), findsOneWidget);
    await tester.tap(find.text('5 GB'));
    await tester.pumpAndSettle();
    expect(find.textContaining('上限 5.00 GB'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('QQ and Kugou crypto helpers compute deterministic signatures and convert KRC', () {
    final signA = qqZzcSign('{"comm":{"ct":24}}');
    final signB = qqZzcSign('{"comm":{"ct":24}}');
    expect(signA, equals(signB));
    expect(signA, startsWith('zzc'));
    expect(signA.length, greaterThan(16));

    expect(qqHash33('abc'), greaterThan(0));
    expect(kgCalculateMid('sample-guid'), equals(kgCalculateMid('sample-guid')));
    expect(
      kgSignatureWeb({'appid': 1014, 'clienttime': 12345}),
      hasLength(32),
    );
    expect(
      kgSignatureAndroid({'appid': 1005, 'userid': 0}, '{"k":"v"}'),
      hasLength(32),
    );

    const krc = '[1500,2000]<0,500,0>光<500,500,0>影\n[12000,1000]<0,400,0>律动';
    final lrc = kgConvertKrcToLrc(krc);
    final parsed = LyricLine.parseLrc(lrc);
    expect(parsed, hasLength(2));
    expect(parsed[0].text, '光影');
    expect(parsed[0].timestamp, const Duration(milliseconds: 1500));
    expect(parsed[1].text, '律动');
    expect(parsed[1].timestamp, const Duration(seconds: 12));
  });

  test('Multi-platform models isolate identities, AuthState likes and SearchResults', () {
    const neSong = SongItem(
      id: 101,
      name: 'Track Same Name',
      artists: [ArtistItem(id: 1, name: 'Singer')],
      album: AlbumItem(id: 2, name: 'Album W', picUrl: ''),
      duration: Duration(minutes: 3),
      platform: MusicPlatform.netease,
    );
    const qqSong = SongItem(
      id: 0,
      sourceId: '0039MnYb0qxYhV',
      name: 'Track Same Name',
      artists: [
        ArtistItem(
          id: 0,
          sourceId: '0025NhlN2yWrP4',
          name: 'Singer',
          platform: MusicPlatform.qq,
        ),
      ],
      album: AlbumItem(
        id: 0,
        sourceId: '000MkMni19ClKG',
        name: 'Album Q',
        picUrl: '',
        platform: MusicPlatform.qq,
      ),
      duration: Duration(minutes: 3),
      platform: MusicPlatform.qq,
    );
    const kgSong = SongItem(
      id: 0,
      hash: 'A1B2C3D4',
      name: 'Track Same Name',
      artists: [ArtistItem(id: 99, name: 'Singer', platform: MusicPlatform.kugou)],
      album: AlbumItem(id: 88, name: 'Album K', picUrl: '', platform: MusicPlatform.kugou),
      duration: Duration(minutes: 3),
      platform: MusicPlatform.kugou,
    );

    expect(neSong.uniqueKey, 'W:101');
    expect(qqSong.uniqueKey, 'Q:0039MnYb0qxYhV');
    expect(kgSong.uniqueKey, 'K:A1B2C3D4');
    expect(
      {neSong.uniqueKey, qqSong.uniqueKey, kgSong.uniqueKey},
      hasLength(3),
    );
    expect(qqSong.hasIdentity, isTrue);
    expect(kgSong.hasIdentity, isTrue);

    const targetQ1 = MediaTarget(platform: MusicPlatform.qq, sourceId: '0039MnYb0qxYhV');
    const targetQ2 = MediaTarget(platform: MusicPlatform.qq, sourceId: '0039MnYb0qxYhV');
    const targetK = MediaTarget(platform: MusicPlatform.kugou, sourceId: 'A1B2C3D4');
    expect(targetQ1, equals(targetQ2));
    expect(targetQ1.hashCode, equals(targetQ2.hashCode));
    expect(targetQ1, isNot(equals(targetK)));

    final auth = _MultiPlatformAuthNotifier().build();
    expect(auth.isPlatformLoggedIn(MusicPlatform.netease), isTrue);
    expect(auth.isPlatformLoggedIn(MusicPlatform.qq), isTrue);
    expect(auth.isPlatformLoggedIn(MusicPlatform.kugou), isFalse);
    expect(
      auth.loggedInPlatforms,
      equals([MusicPlatform.netease, MusicPlatform.qq]),
    );
    expect(auth.isSongLiked(neSong), isTrue);
    expect(auth.isSongLiked(qqSong), isTrue);
    expect(auth.isSongLiked(kgSong), isFalse);

    const searchResults = SearchResults(
      songs: [neSong, qqSong, kgSong],
      byPlatform: {
        MusicPlatform.netease: SearchBundle(songs: [neSong]),
        MusicPlatform.qq: SearchBundle(songs: [qqSong]),
        MusicPlatform.kugou: SearchBundle(songs: [kgSong]),
      },
    );
    expect(searchResults.filteredBy(MusicPlatform.qq).songs, equals([qqSong]));
    expect(searchResults.filteredBy(MusicPlatform.kugou).songs, equals([kgSong]));
  });

  testWidgets('SongRow displays title, artist + album and separate W/Q/K badges',
      (tester) async {
    const songs = [
      SongItem(
        id: 1,
        name: '晴天',
        artists: [ArtistItem(id: 10, name: '周杰伦')],
        album: AlbumItem(id: 20, name: '叶惠美', picUrl: ''),
        duration: Duration(minutes: 4, seconds: 29),
        platform: MusicPlatform.netease,
      ),
      SongItem(
        id: 0,
        sourceId: 'qq-mid-2',
        name: '七里香',
        artists: [ArtistItem(id: 0, sourceId: 'jay-q', name: '周杰伦', platform: MusicPlatform.qq)],
        album: AlbumItem(id: 0, sourceId: 'alb-q', name: '七里香', picUrl: '', platform: MusicPlatform.qq),
        duration: Duration(minutes: 4, seconds: 59),
        platform: MusicPlatform.qq,
      ),
      SongItem(
        id: 0,
        hash: 'kg-hash-3',
        name: '青花瓷',
        artists: [ArtistItem(id: 30, name: '周杰伦', platform: MusicPlatform.kugou)],
        album: AlbumItem(id: 40, name: '我很忙', picUrl: '', platform: MusicPlatform.kugou),
        duration: Duration(minutes: 3, seconds: 59),
        platform: MusicPlatform.kugou,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < songs.length; i++)
                  SongRow(
                    index: i,
                    song: songs[i],
                    isPlaying: i == 0,
                    isLiked: false,
                    onTap: () {},
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlatformBadge), findsNWidgets(3));
    expect(find.text('W'), findsOneWidget);
    expect(find.text('Q'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
    expect(find.text('晴天'), findsOneWidget);
    expect(find.text('叶惠美'), findsOneWidget);
    expect(find.text('我很忙'), findsOneWidget);
    expect(
      find.textContaining('周杰伦', findRichText: true),
      findsNWidgets(3),
    );
    expect(tester.takeException(), isNull);

    // Compact mobile viewport combines artist + album into subtitle cleanly.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('周杰伦 - 叶惠美', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('周杰伦 - 我很忙', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Aggregation Mode defaults OFF and avatar menu switches single-platform vs aggregated Library',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._offlineRecommendations(),
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          authProvider.overrideWith(_MultiPlatformAuthNotifier.new),
          listenNowProvider.overrideWith(
            (ref) async => const ListenNowData(
              personalizedPlaylists: [
                PlaylistItem(
                  id: 1,
                  name: '精选 W 歌单',
                  coverImgUrl: '',
                  platform: MusicPlatform.netease,
                ),
              ],
              dailySongs: [],
            ),
          ),
          cloudDriveByPlatformProvider.overrideWith(
            (ref, plat) async => CloudDriveData(platform: plat),
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Library: aggregation mode defaults to OFF -> shows only NetEase.
    await tester.tap(find.text('资料库').last);
    await tester.pumpAndSettle();
    expect(find.text('我的云盘'), findsOneWidget);
    expect(find.text('QQ精选歌单'), findsNothing);

    // Tap Avatar to open secondary account/mode menu and enable Aggregation Mode.
    await tester.tap(find.byType(MobileAccountAvatarButton));
    await tester.pumpAndSettle();
    expect(find.text('多平台账号与模式'), findsOneWidget);
    expect(find.text('聚合模式'), findsOneWidget);

    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();

    // Dismiss sheet by dragging down or tapping scrim, then verify Library shows W + Q only.
    Navigator.of(tester.element(find.text('多平台账号与模式'))).pop();
    await tester.pumpAndSettle();

    expect(find.text('网易云音乐'), findsOneWidget);
    expect(find.text('QQ 音乐'), findsOneWidget);
    expect(find.text('酷狗音乐'), findsNothing);
    expect(find.text('我创建的歌单'), findsNWidgets(2));
    expect(find.text('我收藏的歌单'), findsNWidgets(2));
    expect(find.text('我收藏的专辑'), findsNWidgets(2));

    // Open QQ Music's created playlists from categorized aggregated Library.
    await tester.tap(find.text('我创建的歌单').last);
    await tester.pumpAndSettle();
    expect(find.text('QQ精选歌单'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    // Collapse QQ Music section and confirm its categories fold cleanly.
    await tester.tap(find.text('QQ 音乐'));
    await tester.pumpAndSettle();
    expect(find.text('我创建的歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CollapsiblePlatformSidebarGroup collapses platforms and expands categorized playlists',
      (tester) async {
    final auth = _MultiPlatformAuthNotifier().build();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_MultiPlatformAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: 240,
              child: ListView(
                children: [
                  CollapsiblePlatformSidebarGroup(
                    platform: MusicPlatform.netease,
                    nav: const NavigationState(),
                    auth: auth,
                  ),
                  CollapsiblePlatformSidebarGroup(
                    platform: MusicPlatform.qq,
                    nav: const NavigationState(),
                    auth: auth,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('网易云音乐'), findsOneWidget);
    expect(find.text('QQ 音乐'), findsOneWidget);
    expect(find.text('我创建的歌单'), findsNWidgets(2));
    expect(find.text('我收藏的歌单'), findsNWidgets(2));
    expect(find.text('我收藏的专辑'), findsNWidgets(2));
    expect(find.text('我的云盘'), findsOneWidget);
    expect(find.text('QQ精选歌单'), findsNothing);

    // Expand QQ's inline created playlists sub-list.
    await tester.tap(find.byTooltip('展开/收起QQ音乐自建歌单'));
    await tester.pumpAndSettle();
    expect(find.text('QQ精选歌单'), findsOneWidget);

    // Collapse QQ Music group completely.
    await tester.tap(find.text('QQ 音乐'));
    await tester.pumpAndSettle();
    expect(find.text('QQ精选歌单'), findsNothing);
    expect(find.text('我创建的歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('QQMusicClient.mergeSetCookies preserves p_skey when empty/expired deletion cookies follow', () {
    final cookies = <String, String>{};
    QQMusicClient.mergeSetCookies(cookies, [
      'p_skey=REAL_PSKEY_TOKEN; PATH=/; DOMAIN=graph.qq.com; Secure;',
      'p_skey=; EXPIRES=Thu, 01 Jan 1970 00:00:01 GMT; PATH=/; DOMAIN=.qq.com;',
      'uin=o0123456; PATH=/; DOMAIN=.qq.com;',
      'pt4_token=TOKEN4; Max-Age=86400; Path=/;',
      'pt4_token=DEAD; Max-Age=0; Path=/;',
    ]);

    expect(cookies['p_skey'], 'REAL_PSKEY_TOKEN');
    expect(cookies['uin'], 'o0123456');
    expect(cookies['pt4_token'], 'TOKEN4');
  });

  testWidgets('LoginDialog for QQ Music renders crisp segmented QQ/WeChat switch',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const Scaffold(
            body: LoginDialog(initialPlatform: MusicPlatform.qq),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('登录QQ 音乐账号'), findsOneWidget);
    expect(find.text('手机 QQ 扫码'), findsOneWidget);
    expect(find.text('微信扫码'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('DesktopLyricsConfig round-trips and PlayerState.resolveLyricFrame computes karaoke progress', () {
    const cfg = DesktopLyricsConfig(
      enabled: true,
      locked: true,
      twoLineMode: true,
      showTranslation: true,
      karaokeHighlight: true,
      fontSize: 30,
      fontWeight: 800,
      fontFamily: 'Microsoft YaHei UI',
      activeColorValue: 0xFF14B866,
      backgroundOpacity: 0.25,
      cornerRadius: 18,
      textAlign: DesktopLyricAlign.left,
      windowWidth: 820,
      windowHeight: 130,
      windowX: 120,
      windowY: 640,
      timeOffsetMs: -250,
    );
    final restored = DesktopLyricsConfig.fromJson(cfg.toJson());
    expect(restored.enabled, isTrue);
    expect(restored.locked, isTrue);
    expect(restored.fontSize, 30);
    expect(restored.fontWeight, 800);
    expect(restored.fontFamily, 'Microsoft YaHei UI');
    expect(restored.activeColorValue, 0xFF14B866);
    expect(restored.backgroundOpacity, closeTo(0.25, 0.001));
    expect(restored.textAlign, DesktopLyricAlign.left);
    expect(restored.windowX, 120);
    expect(restored.windowY, 640);
    expect(restored.timeOffsetMs, -250);

    const pState = PlayerState(
      queue: [
        SongItem(
          id: 1,
          name: 'Lyric Track',
          artists: [ArtistItem(id: 1, name: 'Singer')],
          album: AlbumItem(id: 1, name: 'Alb', picUrl: ''),
          duration: Duration(seconds: 30),
        ),
      ],
      currentIndex: 0,
      isPlaying: true,
      position: Duration(seconds: 6),
      duration: Duration(seconds: 30),
      lyrics: [
        LyricLine(
          timestamp: Duration(seconds: 2),
          text: 'First line',
          translation: '第一句',
        ),
        LyricLine(
          timestamp: Duration(seconds: 10),
          text: 'Second line',
        ),
      ],
    );
    final frame = pState.resolveLyricFrame(twoLineMode: true, showTranslation: true);
    expect(frame.mainLine, 'First line');
    expect(frame.subLine, '第一句');
    expect(frame.lineProgress, closeTo(0.5, 0.01));

    final calibrated = pState.resolveLyricFrame(
      twoLineMode: true,
      showTranslation: true,
      timeOffsetMs: 4200,
    );
    expect(calibrated.mainLine, 'Second line');

    final noTrans = pState.resolveLyricFrame(twoLineMode: true, showTranslation: false);
    expect(noTrans.subLine, 'Second line');
  });

  test('Kugou cloud AES/RSA helpers and CloudSongItem.fromKugouJson work cleanly', () {
    final enc = kgPlaylistAesEncrypt({'page': 1, 'pagesize': 50, 'getkmr': 1});
    final dec = kgPlaylistAesDecrypt(enc.cipherBytes, enc.key);
    expect(dec, isA<Map>());
    expect((dec as Map)['page'], 1);
    expect(dec['pagesize'], 50);

    expect(kgSignCloudKey('ABCDEF012345', 20026), hasLength(32));

    final kgCloud = CloudSongItem.fromKugouJson({
      'kv_id': 900123,
      'album_audio_id': 456789,
      'hash': 'DEADBEEF123456',
      'name': 'Demo Singer - Cloud Song.flac',
      'filesize': 41943040,
      'bitrate': 1020,
      'timelen': 245000,
    });
    expect(kgCloud.platform, MusicPlatform.kugou);
    expect(kgCloud.kvId, 900123);
    expect(kgCloud.song.isCloudTrack, isTrue);
    expect(kgCloud.song.name, 'Cloud Song');
    expect(kgCloud.song.artistNames, 'Demo Singer');
    expect(kgCloud.qualityBadge, '无损 · 40.0 MB');
  });

  testWidgets('SearchPage renders categorized official hot searches and deletable search history',
      (tester) async {
    tester.view.physicalSize = const Size(420, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          platformHotSearchProvider.overrideWith(
            (ref, plat) async => [
              HotSearchItem(
                keyword: '${plat.shortLabel}榜首热词',
                description: '热度飙升',
                badgeLabel: '热',
                platform: plat,
              ),
              HotSearchItem(
                keyword: '${plat.shortLabel}第二热词',
                platform: plat,
              ),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const Scaffold(body: SearchPage(query: '')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('官方热搜榜'), findsOneWidget);
    expect(find.text('全部官方榜单'), findsOneWidget);
    expect(find.text('网易云榜首热词'), findsOneWidget);

    // Switch hot search category to QQ Music
    await tester.tap(find.text('Q QQ音乐热搜'));
    await tester.pumpAndSettle();
    expect(find.text('QQ音乐榜首热词'), findsOneWidget);

    // Enter search query to record search history, then return/delete individual & all
    await tester.enterText(find.byType(TextField), '测试关键词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('最近搜索'), findsOneWidget);
    final historyChip = find.descendant(
      of: find.byType(Wrap),
      matching: find.text('测试关键词'),
    );
    expect(historyChip, findsOneWidget);

    // Delete single item via X icon inside history chip
    await tester.tap(
      find.descendant(
        of: find.byType(Wrap),
        matching: find.byIcon(CupertinoIcons.xmark),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('最近搜索'), findsNothing);
    expect(historyChip, findsNothing);

    // Record another query and clear all via 清空记录
    await tester.enterText(find.byType(TextField), '另一条搜索');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('清空记录'), findsOneWidget);
    await tester.tap(find.text('清空记录'));
    await tester.pumpAndSettle();
    expect(find.text('最近搜索'), findsNothing);
    final tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.textAlignVertical, TextAlignVertical.center);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MobileShell preserves Playlist scroll offset when returning from Artist/Album',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const sampleArtist = ArtistItem(id: 501, name: 'Scroll Artist');
    const sampleAlbum = AlbumItem(
      id: 601,
      name: 'Scroll Album',
      picUrl: '',
      artistName: 'Scroll Artist',
    );
    final tracks = List<SongItem>.generate(
      45,
      (i) => SongItem(
        id: 1000 + i,
        name: 'Track $i',
        artists: const [sampleArtist],
        album: sampleAlbum,
        duration: const Duration(minutes: 3, seconds: 20),
      ),
    );
    const playlist = PlaylistItem(
      id: 777,
      name: 'Long Scroll Playlist',
      coverImgUrl: '',
      creatorUserId: 1,
      creatorName: 'Tester',
      trackCount: 45,
    );

    final container = ProviderContainer(
      overrides: [
        ..._offlineRecommendations(),
        playerProvider.overrideWith(_StubPlayerNotifier.new),
        authProvider.overrideWith(_StubAuthNotifier.new),
        listenNowProvider.overrideWith(
          (ref) async => ListenNowData(
            personalizedPlaylists: const [playlist],
            dailySongs: tracks.take(2).toList(),
          ),
        ),
        playlistDetailProvider.overrideWith(
          (ref, target) async => PlaylistDetailResult(
            playlist: playlist,
            tracks: tracks,
          ),
        ),
        artistDetailProvider.overrideWith(
          (ref, target) async => ArtistDetailResult(
            artist: sampleArtist,
            hotSongs: tracks.take(3).toList(),
            albums: const [sampleAlbum],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const MobileShell(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open long playlist
    await tester.ensureVisible(find.text('Long Scroll Playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long Scroll Playlist'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailPage), findsOneWidget);

    // Scroll deep down the playlist
    final scrollViewFinder = find.byType(CustomScrollView);
    await tester.drag(scrollViewFinder, const Offset(0, -1400));
    await tester.pumpAndSettle();

    final scrolledPixels =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(scrolledPixels, greaterThan(500));

    // Push Artist page while scrolled down
    container.read(navigationProvider.notifier).openArtistItem(sampleArtist);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistDetailPage), findsOneWidget);

    // Return back -> PlaylistDetailPage restores previous offset instead of jumping to 0
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistDetailPage), findsOneWidget);

    final restoredPixels =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(restoredPixels, closeTo(scrolledPixels, 2.0));
    expect(tester.takeException(), isNull);
  });

  test('PlayerState.findLyricIndexAt binary search and AppPaths.pruneAudioCacheLru work cleanly',
      () async {
    const lines = [
      LyricLine(timestamp: Duration(seconds: 1), text: 'L0'),
      LyricLine(timestamp: Duration(seconds: 5), text: 'L1'),
      LyricLine(timestamp: Duration(seconds: 10), text: 'L2'),
      LyricLine(timestamp: Duration(seconds: 20), text: 'L3'),
      LyricLine(timestamp: Duration(seconds: 35), text: 'L4'),
    ];
    expect(
      PlayerState.findLyricIndexAt(lines, const Duration(milliseconds: 500)),
      -1,
    );
    expect(
      PlayerState.findLyricIndexAt(
        lines,
        const Duration(seconds: 5, milliseconds: 200),
        hintIndex: 0,
      ),
      1,
    );
    expect(
      PlayerState.findLyricIndexAt(
        lines,
        const Duration(seconds: 22),
        hintIndex: 0,
      ),
      3,
    );
    expect(
      PlayerState.findLyricIndexAt(
        lines,
        const Duration(seconds: 2),
        hintIndex: 4,
      ),
      0,
    );

    final tempDir = await Directory.systemTemp.createTemp('lumen_lru_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final fOld = File(AppPaths.join(tempDir.path, 'old.flac'))
      ..writeAsBytesSync(List<int>.filled(600, 1));
    await fOld.setLastModified(DateTime(2025, 1, 1));

    final fMid = File(AppPaths.join(tempDir.path, 'mid.flac'))
      ..writeAsBytesSync(List<int>.filled(600, 2));
    await fMid.setLastModified(DateTime(2025, 1, 2));

    final fNew = File(AppPaths.join(tempDir.path, 'new.flac'))
      ..writeAsBytesSync(List<int>.filled(600, 3));
    await fNew.setLastModified(DateTime(2025, 1, 3));

    final unlimitedDeleted = await AppPaths.pruneAudioCacheLru(
      dirOverride: tempDir,
      maxBytes: 0,
    );
    expect(unlimitedDeleted, 0);
    expect(await fMid.exists(), isTrue);

    final deletedCount = await AppPaths.pruneAudioCacheLru(
      dirOverride: tempDir,
      maxBytes: 1200,
      excludePath: fNew.path,
    );
    expect(deletedCount, 1);
    expect(await fOld.exists(), isFalse);
    expect(await fMid.exists(), isTrue);
    expect(await fNew.exists(), isTrue);
  });

  testWidgets('SmoothPageSwitcher keeps pop transitions 100% opaque without ghosting',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppleMusicTheme.light(),
        home: const SmoothPageSwitcher(
          pageKey: ValueKey('page-a'),
          transition: NavTransition.tab,
          child: Center(child: Text('Page A')),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppleMusicTheme.light(),
        home: const SmoothPageSwitcher(
          pageKey: ValueKey('page-b'),
          transition: NavTransition.push,
          child: Center(child: Text('Page B')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppleMusicTheme.light(),
        home: const SmoothPageSwitcher(
          pageKey: ValueKey('page-a'),
          transition: NavTransition.pop,
          child: Center(child: Text('Page A')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));

    final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
    for (final op in opacities) {
      expect(op.opacity, 1.0);
    }
    await tester.pumpAndSettle();
    expect(find.text('Page A'), findsOneWidget);
    expect(find.text('Page B'), findsNothing);
  });

  testWidgets('LyricsOverlay hides desktop lyrics buttons and shows audio channel picker',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    expect(
      WindowsMpvPlayer.classifyDeviceKind('auto', 'Autoselect device'),
      AudioOutputKind.auto,
    );
    expect(
      WindowsMpvPlayer.classifyDeviceKind(
        'wasapi/{1}',
        '扬声器 (Realtek(R) Audio)',
      ),
      AudioOutputKind.speaker,
    );
    expect(
      WindowsMpvPlayer.classifyDeviceKind('wasapi/{2}', '耳机 (USB Audio)'),
      AudioOutputKind.headphone,
    );
    expect(
      WindowsMpvPlayer.classifyDeviceKind(
        'wasapi/{3}',
        '耳机 (WH-1000XM5 Bluetooth)',
      ),
      AudioOutputKind.bluetooth,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(_StubPlayerNotifier.new),
          authProvider.overrideWith(_StubAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const LyricsOverlay(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('桌面歌词'), findsNothing);
    expect(find.text('桌面歌词开'), findsNothing);
    expect(find.byTooltip('自定义桌面歌词与全局歌词'), findsNothing);
    expect(find.text('无损 FLAC'), findsOneWidget);

    await tester.tap(find.byTooltip('播放渠道：自动'));
    await tester.pumpAndSettle();
    expect(find.text('播放渠道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('WebLoginCredentialExtractor normalizes NetEase, QQ, and Kugou web cookies cleanly', () {
    expect(
      WebLoginCredentialExtractor.extractCredential(
        MusicPlatform.netease,
        {'MUSIC_A': 'guest_only'},
      ),
      isNull,
    );
    expect(
      WebLoginCredentialExtractor.extractCredential(
        MusicPlatform.netease,
        {'MUSIC_U': 'REAL_NETEASE_SESSION_TOKEN_VALUE'},
      ),
      'MUSIC_U=REAL_NETEASE_SESSION_TOKEN_VALUE',
    );

    expect(
      WebLoginCredentialExtractor.extractCredential(
        MusicPlatform.qq,
        {'wxuin': 'o012345678', 'qm_keyst': 'W_X_QQ_KEY_123456', 'euin': 'owv5'},
      ),
      'uin=12345678;qqmusic_key=W_X_QQ_KEY_123456;euin=owv5',
    );

    expect(
      WebLoginCredentialExtractor.extractCredential(
        MusicPlatform.kugou,
        {'KuGoo': 'KugooID%3D987654%26t%3DKG_TOKEN_ABCDEF12%26a_id%3D1014'},
      ),
      'userid=987654;token=KG_TOKEN_ABCDEF12',
    );
    expect(
      WebLoginCredentialExtractor.extractCredential(
        MusicPlatform.kugou,
        const {},
        storage: const {'userInfo': '{"userid":24680,"token":"KG_STORAGE_TOK_99"}'},
      ),
      'userid=24680;token=KG_STORAGE_TOK_99',
    );
  });

  test('LyricLine.parseLrc applies [offset] and interlude endTimestamp accurately', () {
    const rawLrc = '''
[offset:500]
[00:05.50]Line A
[00:08.50]
[00:30.50]Line B
''';
    final parsed = LyricLine.parseLrc(rawLrc);
    expect(parsed.length, 2);
    expect(parsed[0].timestamp, const Duration(milliseconds: 5000));
    expect(parsed[0].endTimestamp, const Duration(milliseconds: 8000));
    expect(parsed[1].timestamp, const Duration(milliseconds: 30000));

    final pState = PlayerState(
      queue: const [
        SongItem(
          id: 7,
          name: 'Gap Track',
          artists: [ArtistItem(id: 1, name: 'S')],
          album: AlbumItem(id: 1, name: 'A', picUrl: ''),
          duration: Duration(seconds: 60),
        ),
      ],
      currentIndex: 0,
      isPlaying: true,
      position: const Duration(milliseconds: 6500),
      duration: const Duration(seconds: 60),
      lyrics: parsed,
    );
    final midFrame = pState.resolveLyricFrame();
    expect(midFrame.mainLine, 'Line A');
    expect(midFrame.lineProgress, closeTo(0.5, 0.01));

    final krcConverted = kgConvertKrcToLrc('[1000,2000]First\n[25000,2000]Second');
    final krcParsed = LyricLine.parseLrc(krcConverted);
    expect(krcParsed.length, 2);
    expect(krcParsed[0].endTimestamp, const Duration(milliseconds: 3000));
  });

  testWidgets('LoginDialog shows Web/Phone tab cleanly without overflow on narrow mobile',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const Scaffold(
            body: LoginDialog(initialPlatform: MusicPlatform.netease),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('扫码登录'), findsOneWidget);
    expect(find.text('网页/手机'), findsOneWidget);
    expect(find.text('Cookie 登录'), findsOneWidget);

    await tester.tap(find.text('网页/手机'));
    await tester.pumpAndSettle();
    expect(find.textContaining('官方登录页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LyricsOverlay centers long active lyric lines without drifting to the top',
      (tester) async {
    tester.view.physicalSize = const Size(960, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final longLyrics = List<LyricLine>.generate(
      40,
      (i) => LyricLine(
        timestamp: Duration(seconds: i * 3),
        text: 'Line $i: A purposefully longer lyric sentence to wrap on screen',
        translation: i.isEven ? '第 $i 行中文双语翻译文本用于验证动态高度居中' : null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(
            () => _LyricTestPlayerNotifier(
              longLyrics,
              const Duration(seconds: 75),
            ),
          ),
          authProvider.overrideWith(_StubAuthNotifier.new),
        ],
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: const LyricsOverlay(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final targetFinder = find.textContaining('Line 25:');
    expect(targetFinder, findsOneWidget);
    final centerY = tester.getCenter(targetFinder).dy;
    // Viewport height is 640; active lyric vertical center should stay near ~320,
    // not drifted up near y <= 140.
    expect(centerY, greaterThan(220.0));
    expect(centerY, lessThan(420.0));
    expect(tester.takeException(), isNull);
  });
}

class _LyricTestPlayerNotifier extends _StubPlayerNotifier {
  final List<LyricLine> _testLyrics;
  final Duration _initialPos;

  _LyricTestPlayerNotifier(this._testLyrics, this._initialPos);

  @override
  PlayerState build() {
    final idx = PlayerState.findLyricIndexAt(_testLyrics, _initialPos);
    positionNotifier.value = _initialPos;
    activeLyricIndexNotifier.value = idx;
    return super.build().copyWith(
          lyrics: _testLyrics,
          position: _initialPos,
        );
  }
}
