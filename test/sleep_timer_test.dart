import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/providers/settings_provider.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/ui/widgets/sleep_timer_sheet.dart';
import 'package:lumen_music/ui/widgets/song_context_menu.dart';

const _song = SongItem(
  id: 1,
  name: 'Night Song',
  artists: [ArtistItem(id: 1, name: 'Artist')],
  album: AlbumItem(id: 1, name: 'Album', picUrl: ''),
  duration: Duration(minutes: 3),
);

/// Plays nothing, but remembers what it was asked to do.
class _RecordingPlayer extends PlayerNotifier {
  final log = <String>[];

  @override
  PlayerState build() => const PlayerState(
    queue: [_song, _song],
    currentIndex: 0,
    isPlaying: true,
  );

  @override
  Future<void> pausePlayback() async {
    log.add('pause');
    state = state.copyWith(isPlaying: false);
  }

  @override
  Future<void> seek(Duration position) async =>
      log.add('seek ${position.inSeconds}');

  @override
  Future<void> next() async => log.add('next');
}

Future<(ProviderContainer, _RecordingPlayer)> _pump(
  WidgetTester tester, {
  double fontScale = 1.0,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(360, 780)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = fontScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final player = _RecordingPlayer();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [playerProvider.overrideWith(() => player)],
      child: MaterialApp(
        theme: AppleMusicTheme.dark(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Column(
              children: [
                TextButton(
                  onPressed: () => showSleepTimerSheet(context),
                  child: const Text('open timer'),
                ),
                TextButton(
                  onPressed: () => showSongContextMenu(
                    context: context,
                    ref: ref,
                    globalPosition: Offset.zero,
                    song: _song,
                    showSleepTimer: true,
                  ),
                  child: const Text('open menu'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.text('open timer')),
  );
  // Let the saved settings load, as they have long before anyone sets a timer.
  container.read(settingsProvider);
  await tester.pumpAndSettle();
  return (container, player);
}

void main() {
  test('lengths read naturally', () {
    expect(formatSleepLength(25), '25 分钟');
    expect(formatSleepLength(60), '1 小时');
    expect(formatSleepLength(90), '1 小时 30 分钟');
    expect(
      formatSleepCountdown(const Duration(minutes: 9, seconds: 5)),
      '09:05',
    );
    expect(
      formatSleepCountdown(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  for (final fontScale in [1.0, 1.5]) {
    testWidgets('a length is chosen with one tap at font size $fontScale', (
      tester,
    ) async {
      final (container, _) = await _pump(tester, fontScale: fontScale);
      await tester.tap(find.text('open timer'));
      await tester.pumpAndSettle();
      expect(find.text('定时关闭'), findsOneWidget);
      for (final label in ['不开启', '10', '20', '30', '45', '60', '90', '自定义']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('播完整首歌再停止'), findsOneWidget);

      await tester.tap(find.text('30'));
      await tester.pumpAndSettle();
      // The sheet closes and says what will happen.
      expect(find.text('定时关闭'), findsNothing);
      expect(find.text('30 分钟后暂停播放'), findsOneWidget);
      final settings = container.read(settingsProvider);
      expect(settings.sleepTimerMinutes, 30);
      expect(settings.sleepTimerRemaining, const Duration(minutes: 30));

      container.read(settingsProvider.notifier).cancelSleepTimer();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a length of its own is set on the wheel', (tester) async {
    final (container, _) = await _pump(tester, fontScale: 1.5);
    await tester.tap(find.text('open timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(find.text('定时 25 分钟'), findsOneWidget);
    await tester.tap(find.text('定时 25 分钟'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).sleepTimerMinutes, 25);

    // Opened again, the chosen length is marked as such.
    await tester.tap(find.text('open timer'));
    await tester.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    expect(find.textContaining(' 后暂停播放'), findsOneWidget);
    await tester.tap(find.text('不开启'));
    await tester.pumpAndSettle();
    expect(find.text('已关闭定时'), findsOneWidget);
    expect(container.read(settingsProvider).hasActiveSleepTimer, isFalse);
  });

  testWidgets(
    'the menu of the player leads to the timer and shows what is left',
    (tester) async {
      final (container, _) = await _pump(tester);
      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      expect(find.text('未开启'), findsOneWidget);
      await tester.tap(find.text('定时关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      await tester.tap(find.text('open menu'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(r'^09:5\d$')), findsOneWidget);
      container.read(settingsProvider.notifier).cancelSleepTimer();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('time up: playback pauses at once', (tester) async {
    final (container, player) = await _pump(tester);
    container
        .read(settingsProvider.notifier)
        .startSleepTimer(const Duration(minutes: 10));
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    expect(player.log, ['pause']);
    expect(container.read(settingsProvider).hasActiveSleepTimer, isFalse);
  });

  testWidgets('time up with "finish the song": the song ends, then it stops', (
    tester,
  ) async {
    final (container, player) = await _pump(tester);
    final settings = container.read(settingsProvider.notifier);
    await settings.setSleepFinishTrack(true);
    settings.startSleepTimer(const Duration(minutes: 10));
    await tester.pump(const Duration(minutes: 10, seconds: 1));
    // Still playing, waiting for the song to end.
    expect(player.log, isEmpty);
    expect(container.read(settingsProvider).sleepAfterCurrentTrack, isTrue);

    player.handleTrackCompleted();
    await tester.pump();
    // It does not go on to the next song.
    expect(player.log, containsAll(['pause', 'seek 0']));
    expect(player.log, isNot(contains('next')));
    expect(container.read(settingsProvider).hasActiveSleepTimer, isFalse);

    // Afterwards songs follow each other again.
    player.handleTrackCompleted();
    expect(player.log.last, 'next');
  });

  testWidgets('"finish the song" is remembered', (tester) async {
    final (container, _) = await _pump(tester);
    await container.read(settingsProvider.notifier).setSleepFinishTrack(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().join(), isNotEmpty);
    expect(
      prefs.getKeys().map(prefs.get).join(),
      contains('"sleepFinishTrack":true'),
    );
  });
}
