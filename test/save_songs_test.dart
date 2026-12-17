import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lumen_music/core/library/song_batch.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/providers/auth_provider.dart';
import 'package:lumen_music/providers/navigation_provider.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/providers/queue_source.dart';
import 'package:lumen_music/providers/recommend_provider.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/ui/widgets/queue_drawer.dart';
import 'package:lumen_music/ui/widgets/save_actions.dart';

SongItem _song(
  int id,
  String name, {
  String artist = '歌手',
  MusicPlatform platform = MusicPlatform.netease,
}) =>
    SongItem(
      id: id,
      name: name,
      artists: [ArtistItem(id: 0, name: artist)],
      album: const AlbumItem(id: 0, name: '', picUrl: ''),
      duration: const Duration(minutes: 3),
      platform: platform,
      sourceId: '$id',
    );

const _mine = PlaylistItem(id: 1, name: '跑步', coverImgUrl: '');
const _theirs = PlaylistItem(
  id: 2,
  name: '欧美私人订制',
  coverImgUrl: '',
  creatorUserId: 99,
);

/// Answers like the platforms would, and notes what it was asked to do.
class _FakeAuth extends AuthNotifier {
  final bool canSave;
  final List<String> log = [];

  _FakeAuth({this.canSave = true});

  @override
  AuthState build() => const AuthState(
        sessions: {
          MusicPlatform.netease: PlatformAccountSession(
            platform: MusicPlatform.netease,
            user: UserProfile(userId: 7, nickname: '我', avatarUrl: ''),
            playlists: [_mine],
          ),
        },
      );

  @override
  Future<({bool ok, String message})> setPlaylistSaved(
    PlaylistItem playlist, {
    required bool saved,
  }) async {
    log.add('${saved ? 'save' : 'remove'} ${playlist.name}');
    return canSave
        ? (ok: true, message: '好了')
        : (ok: false, message: '平台拒绝');
  }

  @override
  Future<({bool ok, PlaylistItem? playlist, String message})> createPlaylist(
    String name, {
    MusicPlatform platform = MusicPlatform.netease,
  }) async {
    log.add('create $name');
    return (
      ok: true,
      playlist: PlaylistItem(id: 3, name: name, coverImgUrl: ''),
      message: '',
    );
  }

  @override
  Future<({bool ok, String message})> addSongsToPlaylistItem(
    PlaylistItem playlist,
    List<SongItem> songs, {
    bool isNew = false,
  }) async {
    log.add('add ${songs.length} to ${playlist.name}${isNew ? ' (new)' : ''}');
    return (ok: true, message: '收藏完成');
  }
}

/// Keeps a queue, but plays nothing.
class _FakePlayer extends PlayerNotifier {
  final PlayerState initial;

  _FakePlayer(this.initial);

  @override
  PlayerState build() => initial;
}

Future<ProviderContainer> _pumpQueue(
  WidgetTester tester,
  _FakeAuth auth,
  PlayerState player,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(393, 786)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(() => auth),
        playerProvider.overrideWith(() => _FakePlayer(player)),
      ],
      child: MaterialApp(
        theme: AppleMusicTheme.dark(),
        home: const Scaffold(body: QueueDrawer()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(QueueDrawer)));
}

Future<void> _pump(
  WidgetTester tester,
  _FakeAuth auth,
  void Function(BuildContext context, WidgetRef ref) onTap,
) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authProvider.overrideWith(() => auth)],
      child: MaterialApp(
        theme: AppleMusicTheme.dark(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: TextButton(
                onPressed: () => onTap(context, ref),
                child: const Text('开始'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('开始'));
  await tester.pumpAndSettle();
}

void main() {
  final songs = [_song(1, 'A'), _song(2, 'B')];

  group('collectForPlatform', () {
    Future<SongItem?> none(SongItem song, MusicPlatform platform) async => null;

    test('keeps the order and leaves out what is there already', () async {
      final result = await collectForPlatform(
        [_song(3, 'C'), _song(1, 'A'), _song(3, 'C'), _song(2, 'B')],
        MusicPlatform.netease,
        known: {_song(1, 'A').uniqueKey},
        findSubstitute: none,
      );
      expect(result.songs.map((s) => s.name), ['C', 'B']);
      expect(result.missing, 0);
    });

    test('takes the same song from the other platform, never another one',
        () async {
      final result = await collectForPlatform(
        [
          _song(1, '晴天', artist: '周杰伦', platform: MusicPlatform.qq),
          _song(2, '稻香', artist: '周杰伦', platform: MusicPlatform.qq),
          _song(3, '出错', platform: MusicPlatform.qq),
        ],
        MusicPlatform.netease,
        findSubstitute: (song, _) async => switch (song.name) {
          '晴天' => _song(11, '晴天 (Live)', artist: '周杰伦'),
          '稻香' => _song(12, '稻香', artist: '翻唱的人'),
          _ => throw Exception('offline'),
        },
      );
      expect(result.songs.map((s) => s.id), [11]);
      expect(result.missing, 2);
    });
  });

  testWidgets('a whole list goes into a new playlist with a ready name',
      (tester) async {
    final auth = _FakeAuth();
    await _pump(
      tester,
      auth,
      (context, ref) => showSaveSongsSheet(
        context,
        ref,
        songs: songs,
        suggestedName: datedName('每日推荐', DateTime(2026, 12, 16)),
      ),
    );
    expect(find.text('收藏 2 首歌到'), findsOneWidget);
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '创建'));
    await tester.pumpAndSettle();
    expect(auth.log, [
      'create 每日推荐 12月16日',
      'add 2 to 每日推荐 12月16日 (new)',
    ]);
    expect(find.text('收藏完成'), findsOneWidget);
  });

  testWidgets('a whole list goes into an existing playlist', (tester) async {
    final auth = _FakeAuth();
    await _pump(
      tester,
      auth,
      (context, ref) => showSaveSongsSheet(
        context,
        ref,
        songs: songs,
        suggestedName: '每日推荐',
      ),
    );
    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();
    expect(auth.log, ['add 2 to 跑步']);
  });

  testWidgets('a playlist is saved as it is', (tester) async {
    final auth = _FakeAuth();
    await _pump(
      tester,
      auth,
      (context, ref) => togglePlaylistSaved(
        context,
        ref,
        _theirs,
        loadSongs: () async => fail('not needed'),
      ),
    );
    expect(auth.log, ['save 欧美私人订制']);
    expect(find.text('好了'), findsOneWidget);
  });

  testWidgets('a playlist the platform refuses can be copied instead',
      (tester) async {
    final auth = _FakeAuth(canSave: false);
    await _pump(
      tester,
      auth,
      (context, ref) => togglePlaylistSaved(
        context,
        ref,
        _theirs,
        loadSongs: () async => songs,
      ),
    );
    expect(find.textContaining('平台拒绝'), findsOneWidget);
    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();
    expect(auth.log, ['save 欧美私人订制', 'add 2 to 跑步']);
  });

  group('the queue', () {
    final daily = QueueSource.mix(SongMix.daily);
    final theirs = QueueSource.playlist(_theirs);

    testWidgets('leads from every song to where it came from', (tester) async {
      final container = await _pumpQueue(
        tester,
        _FakeAuth(),
        PlayerState(
          queue: songs,
          currentIndex: 0,
          sources: {songs[0].uniqueKey: daily, songs[1].uniqueKey: theirs},
        ),
      );
      final nav = container.read(navigationProvider.notifier)
        ..toggleLyricsOverlay(true)
        ..toggleQueueDrawer(true);

      await tester.tap(find.bySemanticsLabel('打开歌单「欧美私人订制」'));
      await tester.pumpAndSettle();
      var state = container.read(navigationProvider);
      expect(state.selectedPlaylistTarget, _theirs.toTarget());
      expect(state.showQueueDrawer, isFalse);
      expect(state.showLyricsOverlay, isFalse);

      // Already there: no second copy of the page to go back through.
      nav.openSource(theirs);
      expect(container.read(navigationProvider).routeId, state.routeId);

      // The line at the top is for the current song.
      expect(find.text('来自：'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('打开歌单「每日推荐」'));
      state = container.read(navigationProvider);
      expect(state.section, AppSection.mix);
      expect(state.selectedMix?.mix, SongMix.daily);
      nav.goBack();
      expect(
        container.read(navigationProvider).selectedPlaylistTarget,
        _theirs.toTarget(),
      );
    });

    testWidgets('is saved under a name of the listener', (tester) async {
      final auth = _FakeAuth();
      await _pumpQueue(
        tester,
        auth,
        PlayerState(
          queue: songs,
          currentIndex: 0,
          sources: {for (final song in songs) song.uniqueKey: theirs},
        ),
      );
      await tester.tap(find.byTooltip('收藏歌单'));
      await tester.pumpAndSettle();
      // The name of the playlist is there to start from.
      expect(find.widgetWithText(TextField, '欧美私人订制'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '通勤路上');
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
      expect(auth.log, ['create 通勤路上', 'add 2 to 通勤路上 (new)']);
    });

    test('takes the open page as the source', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(navigationProvider.notifier);
      QueueSource? source() =>
          QueueSource.ofPage(container.read(navigationProvider));

      expect(source(), isNull);
      nav.openPlaylistItem(_theirs);
      expect(source(), theirs);
      nav.openMix(SongMix.daily);
      expect(source(), daily);
      nav.openSearch('A');
      expect(source(), isNull);
      nav.goBack();
      nav.toggleLyricsOverlay(true);
      expect(source(), isNull);
    });

    testWidgets('loses songs one by one or all at once', (tester) async {
      final container = await _pumpQueue(
        tester,
        _FakeAuth(),
        PlayerState(
          queue: [...songs, _song(3, 'C'), _song(4, 'D')],
          currentIndex: 1,
        ),
      );
      List<String> names() => [
            for (final song in container.read(playerProvider).queue) song.name,
          ];

      // Every song but the current one can be taken out.
      expect(find.bySemanticsLabel('移出待播清单'), findsNWidgets(3));
      await tester.tap(find.bySemanticsLabel('移出待播清单').first);
      await tester.pumpAndSettle();
      expect(names(), ['B', 'C', 'D']);
      expect(container.read(playerProvider).currentSong?.name, 'B');

      await tester.tap(find.byTooltip('清空'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '清空'));
      await tester.pumpAndSettle();
      expect(names(), ['B']);
      expect(container.read(playerProvider).currentSong?.name, 'B');
    });

    testWidgets('one button goes through all play modes', (tester) async {
      final container = await _pumpQueue(
        tester,
        _FakeAuth(),
        PlayerState(queue: songs, currentIndex: 0),
      );
      final player = container.read(playerProvider.notifier);
      (bool, PlayRepeatMode) mode() {
        final state = container.read(playerProvider);
        return (state.isShuffled, state.repeatMode);
      }

      expect(mode(), (false, PlayRepeatMode.all));
      player.cyclePlayMode();
      expect(mode(), (false, PlayRepeatMode.one));
      player.cyclePlayMode();
      expect(mode(), (true, PlayRepeatMode.all));
      player.cyclePlayMode();
      expect(mode(), (false, PlayRepeatMode.all));
    });
  });

  test('a song brings its translation and best quality along', () {
    final song = SongItem.fromJson({
      'id': 1,
      'name': '花曇り',
      'tns': ['樱花朦胧'],
      'alia': ['某剧主题曲'],
      'hr': {'br': 1},
    });
    expect((song.nameNote, song.qualityTag), ('樱花朦胧', 'Hi-Res'));

    final master = SongItem.fromJson({
      'id': 2,
      'name': 'B',
      'sq': {'br': 1},
      'privilege': {'maxBrLevel': 'jymaster'},
    });
    expect((master.nameNote, master.qualityTag), (null, '超清母带'));
    // Play history and downloads are stored this way.
    final stored = SongItem.fromJson(song.toJson());
    expect((stored.nameNote, stored.qualityTag), ('樱花朦胧', 'Hi-Res'));
  });
}
