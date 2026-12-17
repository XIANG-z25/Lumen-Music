import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lumen_music/core/audio/playback_session.dart';
import 'package:lumen_music/core/recommend/music_taste.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/providers/navigation_provider.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/providers/queue_source.dart';
import 'package:lumen_music/providers/recommend_provider.dart';

SongItem _song(int id, {Duration duration = const Duration(minutes: 3)}) =>
    SongItem(
      id: id,
      name: 'Song $id',
      artists: const [ArtistItem(id: 1, name: 'Artist')],
      album: const AlbumItem(id: 1, name: 'Album', picUrl: ''),
      duration: duration,
      // Local, so that nothing asks the network for lyrics.
      localPath: '/music/$id.flac',
    );

final _a = _song(1);
final _b = _song(2);
final _c = _song(3);

const _playlist = QueueSource(
  AppSection.playlist,
  target: MediaTarget(id: 42, title: 'Night list', coverUrl: 'cover'),
);
const _mix = QueueSource(
  AppSection.mix,
  mix: (mix: SongMix.newReleases, taste: MusicTaste.japanese),
);

Future<void> _save({
  int index = 1,
  Duration position = const Duration(seconds: 70),
  SongItem? song,
}) async {
  await PlaybackSessionStore.saveQueue(
    queue: [_a, _b, _c],
    unshuffled: [_c, _a, _b],
    sources: {
      _a.uniqueKey: _playlist,
      _b.uniqueKey: _playlist,
      _c.uniqueKey: _mix,
    },
    shuffled: true,
    repeatMode: 'one',
  );
  await PlaybackSessionStore.savePlace(
    song: song ?? [_a, _b, _c][index],
    index: index,
    position: position,
  );
}

/// Restores like the real player, but only notes what it would play.
class _RestoringPlayer extends PlayerNotifier {
  final PlayerState initial;
  final played = <(int, Duration)>[];

  _RestoringPlayer([this.initial = const PlayerState()]);

  @override
  PlayerState build() => initial;

  @override
  Future<void> playIndexFrom(int index, Duration start) async =>
      played.add((index, start));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('session_test');
    PlaybackSessionStore.directory = () async => dir;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'the queue, its order and where it was come back as they were',
    () async {
      await _save();
      final session = (await PlaybackSessionStore.load())!;
      expect(session.queue.map((s) => s.name), ['Song 1', 'Song 2', 'Song 3']);
      expect(session.unshuffled.map((s) => s.name), [
        'Song 3',
        'Song 1',
        'Song 2',
      ]);
      expect(session.shuffled, isTrue);
      expect(session.repeatMode, 'one');
      expect(session.index, 1);
      expect(session.position, const Duration(seconds: 70));
      expect(session.sources[_a.uniqueKey], _playlist);
      expect(session.sources[_c.uniqueKey], _mix);
      expect(session.sources[_a.uniqueKey]!.title, 'Night list');
    },
  );

  test('the song is found by name when its place moved', () async {
    await _save(index: 0, song: _c);
    expect((await PlaybackSessionStore.load())!.index, 2);
  });

  test('a song nearly over starts again from the beginning', () async {
    await _save(position: const Duration(minutes: 2, seconds: 59));
    expect((await PlaybackSessionStore.load())!.position, Duration.zero);
  });

  test('nothing saved or a broken file: nothing to restore', () async {
    expect(await PlaybackSessionStore.load(), isNull);
    File('${dir.path}/playback_queue.json').writeAsStringSync('{"queue": [');
    expect(await PlaybackSessionStore.load(), isNull);
  });

  test('opening the app carries on from the same place', () async {
    await _save();
    final player = _RestoringPlayer();
    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith(() => player)],
    );
    addTearDown(container.dispose);
    container.read(playerProvider);

    await player.restoreLastSession(autoPlay: true);
    final state = container.read(playerProvider);
    expect(state.currentSong?.name, 'Song 2');
    expect(state.queue, hasLength(3));
    expect(state.isShuffled, isTrue);
    expect(state.repeatMode, PlayRepeatMode.one);
    expect(state.sources[_b.uniqueKey], _playlist);
    expect(player.positionNotifier.value, const Duration(seconds: 70));
    expect(player.played, [(1, const Duration(seconds: 70))]);
  });

  test(
    'without carrying on, play starts from where the song was left',
    () async {
      await _save();
      final player = _RestoringPlayer();
      final container = ProviderContainer(
        overrides: [playerProvider.overrideWith(() => player)],
      );
      addTearDown(container.dispose);
      container.read(playerProvider);

      await player.restoreLastSession(autoPlay: false);
      expect(player.played, isEmpty);
      expect(container.read(playerProvider).isPlaying, isFalse);

      // Moving the slider before playing changes where it starts.
      await player.seek(const Duration(seconds: 30));
      await player.resumePlayback();
      expect(player.played, [(1, const Duration(seconds: 30))]);
      // The new place is kept as well.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        (await PlaybackSessionStore.load())!.position,
        const Duration(seconds: 30),
      );
    },
  );

  test(
    'a song that took the place of the restored one starts at the top',
    () async {
      await _save();
      final player = _RestoringPlayer();
      final container = ProviderContainer(
        overrides: [playerProvider.overrideWith(() => player)],
      );
      addTearDown(container.dispose);
      container.read(playerProvider);

      await player.restoreLastSession(autoPlay: false);
      // The restored song is taken out of the queue before it was played.
      player.state = player.state.copyWith(queue: [_a, _c]);
      await player.togglePlayPause();
      expect(player.played, [(1, Duration.zero)]);
    },
  );

  test('what is already playing is not replaced', () async {
    await _save();
    final player = _RestoringPlayer(
      PlayerState(queue: [_song(9)], currentIndex: 0, isPlaying: true),
    );
    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith(() => player)],
    );
    addTearDown(container.dispose);
    container.read(playerProvider);

    await player.restoreLastSession(autoPlay: true);
    expect(container.read(playerProvider).currentSong?.name, 'Song 9');
    expect(player.played, isEmpty);
  });
}
