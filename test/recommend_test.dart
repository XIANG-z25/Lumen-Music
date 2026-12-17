import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lumen_music/core/audio/queue_order.dart';
import 'package:lumen_music/core/recommend/music_taste.dart';
import 'package:lumen_music/core/recommend/song_mixer.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/providers/library_provider.dart';
import 'package:lumen_music/providers/navigation_provider.dart';
import 'package:lumen_music/providers/recommend_provider.dart';

SongItem _song(int id, String artist, [String? name]) => SongItem(
      id: id,
      name: name ?? 'Song $id',
      artists: [ArtistItem(id: 0, name: artist)],
      album: const AlbumItem(id: 0, name: '', picUrl: ''),
      duration: const Duration(minutes: 3),
    );

List<int> _ids(Iterable<SongItem> songs) => [for (final s in songs) s.id];

void main() {
  group('mixSongs', () {
    test('takes turns and names every artist once', () {
      final mixed = mixSongs([
        [_song(1, '王菲'), _song(2, '王菲'), _song(3, '李荣浩')],
        [_song(11, 'Adele'), _song(12, 'Sia')],
        [_song(21, 'YOASOBI')],
      ]);
      expect(_ids(mixed), [1, 11, 21, 3, 12]);
    });

    test('drops muted artists, also as guests, and the same song twice', () {
      final duet = SongItem(
        id: 5,
        name: 'Duet',
        artists: const [
          ArtistItem(id: 0, name: 'Sia'),
          ArtistItem(id: 0, name: ' 王菲'),
        ],
        album: const AlbumItem(id: 0, name: '', picUrl: ''),
        duration: Duration.zero,
      );
      final mixed = mixSongs(
        [
          [_song(1, '王菲'), duet, _song(2, 'Adele', 'Hello')],
          [_song(3, 'adele', 'hello '), _song(4, 'Adele', 'Skyfall')],
        ],
        perArtist: 2,
        muted: {artistKey('王菲')},
      );
      expect(_ids(mixed), [2, 4]);
    });

    test('keepRest only moves repeated artists to the end', () {
      final songs = [_song(1, 'A'), _song(2, 'A'), _song(3, 'B')];
      expect(_ids(mixSongs([songs], keepRest: true)), [1, 3, 2]);
      expect(_ids(mixSongs([songs], keepRest: true, limit: 2)), [1, 3]);
    });

    test('compilation credits do not count as one artist', () {
      final songs = [_song(1, '群星'), _song(2, '群星'), _song(3, '')];
      expect(mixSongs([songs]), hasLength(3));
    });
  });

  test('tastes survive saving and are never empty', () {
    final chosen = [MusicTaste.jazz, MusicTaste.korean];
    expect(
      MusicTaste.listFromIds([for (final t in chosen) t.id]),
      [MusicTaste.korean, MusicTaste.jazz],
    );
    expect(MusicTaste.listFromIds(null), MusicTaste.defaults);
    expect(MusicTaste.listFromIds(['gone']), MusicTaste.defaults);
    expect(MusicTaste.values.map((t) => t.id).toSet(),
        hasLength(MusicTaste.values.length));
  });

  test('tastes find the charts of each platform', () {
    PlaylistItem chart(String name) =>
        PlaylistItem(id: name.hashCode, name: name, coverImgUrl: '');
    final charts = [
      for (final name in ['热歌榜', '内地榜', '欧美榜', '美国公告牌榜', '日本公信榜'])
        chart(name),
    ];
    expect(MusicTaste.western.chartIn(charts)?.name, '欧美榜');
    expect(MusicTaste.japanese.chartIn(charts)?.name, '日本公信榜');
    expect(MusicTaste.jazz.chartIn(charts), isNull);
  });

  group('new releases', () {
    ProviderContainer container({bool koreanFails = false}) {
      final c = ProviderContainer(
        overrides: [
          mutedArtistKeysProvider.overrideWithValue(const {}),
          tastesProvider.overrideWithValue(MusicTaste.defaults),
          tasteSongsProvider.overrideWith((ref, taste) async {
            if (koreanFails && taste == MusicTaste.korean) throw 'offline';
            return [
              for (var i = 0; i < 30; i++)
                _song(taste.index * 100 + i, '${taste.id}-$i'),
            ];
          }),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('start with one song of every chosen language', () async {
      final songs = await container().read(newReleasesProvider(null).future);
      expect(_ids(songs.take(4)), [0, 100, 200, 300]);
      expect(songs, hasLength(60));
    });

    test('a failing language does not take the others down', () async {
      final songs = await container(koreanFails: true)
          .read(newReleasesProvider(null).future);
      expect(_ids(songs.take(4)), [0, 100, 200, 1]);
    });

    test('a refresh shows other songs', () async {
      final c = container();
      final sub = c.listen(newReleasesProvider(null).future, (_, _) {});
      final before = _ids((await sub.read()).take(8)).toSet();
      c.read(recommendSeedProvider.notifier).refresh();
      final after = _ids((await sub.read()).take(8)).toSet();
      expect(before.intersection(after), isEmpty);
    });
  });

  group('queue order', () {
    final songs = [for (var i = 0; i < 6; i++) _song(i, 'A$i')];

    test('shuffling keeps the current song and all others', () {
      final shuffled = shuffleQueue(songs, 2, Random(1));
      expect(shuffled.current, 0);
      expect(shuffled.songs.first.id, 2);
      expect(_ids(shuffled.songs)..sort(), [0, 1, 2, 3, 4, 5]);
    });

    test('ending it restores the order around added and removed songs', () {
      final shuffled = shuffleQueue(songs, 2, Random(1));
      final changed = [...shuffled.songs]..insert(1, _song(9, 'new'));
      changed.removeWhere((s) => s.id == 4);
      final restored = restoreQueue(songs, changed, 0);
      expect(_ids(restored.songs), [0, 1, 2, 9, 3, 5]);
      expect(restored.current, 2);
    });

    test('ending it while an added song plays keeps that song', () {
      final restored = restoreQueue(
        songs,
        [songs[3], _song(9, 'new'), songs[0]],
        1,
      );
      expect(_ids(restored.songs), [9, 0, 3]);
      expect(restored.current, 0);
    });

    test('moving songs keeps the current one', () {
      int currentAfter(int from, int to) {
        final moved = moveInQueue((songs: songs, current: 2), from, to);
        return moved.songs[moved.current].id;
      }

      for (var from = 0; from < songs.length; from++) {
        for (var to = 0; to < songs.length; to++) {
          expect(currentAfter(from, to), 2, reason: '$from -> $to');
        }
      }
    });
  });

  test('tabs remember where they were left', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final nav = c.read(navigationProvider.notifier);
    NavigationState state() => c.read(navigationProvider);

    nav.openTaste(MusicTaste.jazz);
    expect(state().rootSection, AppSection.listenNow);
    nav.selectTab(AppSection.search);
    nav.openSearch('hello');
    expect(state().section, AppSection.search);

    nav.selectTab(AppSection.listenNow);
    expect(state().selectedTaste, MusicTaste.jazz);
    expect(state().canGoBack, isTrue);
    nav.goBack();
    expect(state().section, AppSection.listenNow);

    nav.selectTab(AppSection.search);
    expect(state().searchQuery, 'hello');
    // Once more on the same tab leads to its first page.
    nav.selectTab(AppSection.search);
    expect(state().searchQuery, isEmpty);
    expect(state().canGoBack, isFalse);
  });
}
