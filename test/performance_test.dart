import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen_music/core/audio/playback_clock.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/models/settings_models.dart';
import 'package:lumen_music/providers/android_now_playing_bridge.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/ui/widgets/album_art.dart';
import 'package:lumen_music/ui/widgets/blurred_artwork.dart';
import 'package:lumen_music/ui/widgets/song_row.dart';

SongItem _song(int id) => SongItem(
      id: id,
      name: 'Song $id',
      artists: const [ArtistItem(id: 1, name: 'Artist')],
      album: const AlbumItem(id: 2, name: 'Album', picUrl: ''),
      duration: const Duration(minutes: 3),
    );

/// Real sockets instead of the HTTP client mocked by flutter_test.
class _RealHttpOverrides extends HttpOverrides {}

void main() {
  test('Covers avoid a CDN server that accepts connections but stays silent',
      () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final held = <Socket>[];
    silent.listen(held.add);
    // Same port, other address: two servers behind one host name.
    final healthy =
        await HttpServer.bind(InternetAddress.loopbackIPv6, silent.port);
    var served = 0;
    healthy.listen((request) {
      served++;
      request.response
        ..add([1, 2, 3])
        ..close();
    });
    final responseTimeout = NeteaseNetworkImage.responseTimeout;
    final lookupHost = NeteaseNetworkImage.lookupHost;
    NeteaseNetworkImage.responseTimeout = const Duration(milliseconds: 400);
    NeteaseNetworkImage.lookupHost = (_) async => [
          InternetAddress.loopbackIPv4,
          InternetAddress.loopbackIPv6,
        ];
    NeteaseNetworkImage.resetNetworkState();
    addTearDown(() async {
      NeteaseNetworkImage.responseTimeout = responseTimeout;
      NeteaseNetworkImage.lookupHost = lookupHost;
      NeteaseNetworkImage.resetNetworkState();
      for (final socket in held) {
        socket.destroy();
      }
      await silent.close();
      await healthy.close(force: true);
    });

    await HttpOverrides.runWithHttpOverrides(() async {
      final base = 'http://127.0.0.1:${silent.port}';
      final watch = Stopwatch()..start();
      // Several times what one host may have open at once.
      final covers = await Future.wait([
        for (var i = 0; i < 30; i++)
          NeteaseNetworkImage.fetchImageBytes('$base/$i.jpg'),
      ]);
      expect(covers, everyElement([1, 2, 3]));
      expect(served, 30);
      // Only the first few wait for the timeout, the rest go around it.
      expect(watch.elapsedMilliseconds, lessThan(1200));

      final before = held.length;
      await NeteaseNetworkImage.fetchImageBytes('$base/later.jpg');
      expect(held, hasLength(before));
    }, _RealHttpOverrides());
  });

  test('PlaybackClock extrapolates only while running', () {
    var now = Duration.zero;
    final clock = PlaybackClock(now: () => now);

    clock.sync(const Duration(seconds: 10));
    now += const Duration(seconds: 5);
    expect(clock.position, const Duration(seconds: 10));

    clock.setRunning(true);
    now += const Duration(seconds: 3);
    expect(clock.position, const Duration(seconds: 13));

    clock.sync(const Duration(seconds: 60));
    now += const Duration(seconds: 1);
    expect(clock.position, const Duration(seconds: 61));

    clock.setRunning(false);
    now += const Duration(minutes: 1);
    expect(clock.position, const Duration(seconds: 61));
  });

  test('RefreshRateMode falls back to smart for unknown ids', () {
    for (final mode in RefreshRateMode.values) {
      expect(RefreshRateMode.fromId(mode.id), mode);
    }
    expect(RefreshRateMode.fromId(null), RefreshRateMode.smart);
    expect(RefreshRateMode.fromId('nope'), RefreshRateMode.smart);
  });

  test('Lyric timeline and loop mode are encoded for the Android service', () {
    final timeline = encodeLyricTimeline(const [
      LyricLine(
        timestamp: Duration(milliseconds: 1200),
        endTimestamp: Duration(milliseconds: 2500),
        text: 'one',
        translation: ' 一 ',
      ),
      LyricLine(timestamp: Duration(seconds: 3), text: 'two'),
    ]);
    expect(timeline['starts'], [1200, 3000]);
    expect(timeline['ends'], [2500, -1]);
    expect(timeline['texts'], ['one', 'two']);
    expect(timeline['translations'], ['一', '']);

    const player = PlayerState();
    expect(SystemLoopMode.of(player), SystemLoopMode.list);
    expect(
      SystemLoopMode.of(player.copyWith(repeatMode: PlayRepeatMode.one)),
      SystemLoopMode.single,
    );
    expect(
      SystemLoopMode.of(player.copyWith(isShuffled: true)),
      SystemLoopMode.shuffle,
    );
    expect(SystemLoopMode.fromCode(2), SystemLoopMode.single);
    expect(SystemLoopMode.fromCode(9), isNull);
  });

  test('Cover sizes snap to shared buckets', () {
    expect(
      NeteaseNetworkImage.bucketPx(42, 3),
      NeteaseNetworkImage.bucketPx(43, 3),
    );
    // More than 3x density must not ask for larger files.
    expect(
      NeteaseNetworkImage.bucketPx(48, 4),
      NeteaseNetworkImage.bucketPx(48, 3),
    );
  });

  testWidgets('Blurred backdrop is a small texture', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 800, 800),
        Paint()..color = const Color(0xFF3366CC),
      );
      final source = await recorder.endRecording().toImage(800, 800);
      final blurred = await BlurredArtworkBackground.blurToTexture(source);
      expect(blurred.width, lessThanOrEqualTo(128));
      expect(blurred.width, blurred.height);
      source.dispose();
      blurred.dispose();
    });
  });

  testWidgets('SongSliverList builds only the rows near the viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final built = <int>{};
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppleMusicTheme.light(),
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                SongSliverList(
                  itemCount: 5000,
                  itemBuilder: (context, index) {
                    built.add(index);
                    return SongRow(
                      index: index,
                      song: _song(index),
                      isPlaying: false,
                      isLiked: false,
                      onTap: () {},
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(built.length, lessThan(40));

    // Jumping deep into the list must not build everything in between.
    built.clear();
    controller.jumpTo(66.0 * 4000);
    await tester.pump();
    expect(built.length, lessThan(40));
    expect(built, contains(4005));
    expect(find.text('Song 4005'), findsOneWidget);
  });
}
