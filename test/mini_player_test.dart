import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/theme/phone_text_scale.dart';
import 'package:lumen_music/ui/widgets/song_swiper.dart';

SongItem _song(int id) => SongItem(
      id: id,
      name: 'Song $id',
      artists: const [ArtistItem(id: 1, name: 'Artist')],
      album: const AlbumItem(id: 1, name: 'Album', picUrl: ''),
      duration: const Duration(minutes: 3),
    );

void main() {
  testWidgets('swiping changes the song, a short pull does not',
      (tester) async {
    final queue = [_song(1), _song(2), _song(3)];
    var index = 0;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 50,
            child: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return SongSwiper(
                  song: queue[index],
                  index: index,
                  previous: queue[(index - 1) % 3],
                  next: queue[(index + 1) % 3],
                  onPrevious: () => update(() => index = (index - 1) % 3),
                  onNext: () => update(() => index = (index + 1) % 3),
                  builder: (song, {required isCurrent}) =>
                      SizedBox.expand(child: Text(song.name)),
                );
              },
            ),
          ),
        ),
      ),
    );
    final swiper = find.byType(SongSwiper);

    // The next song is already visible while the finger is still down.
    final gesture = await tester.startGesture(tester.getCenter(swiper));
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(find.text('Song 2'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(index, 0);
    expect(find.text('Song 2'), findsNothing);

    await tester.fling(swiper, const Offset(-120, 0), 900);
    await tester.pumpAndSettle();
    expect(index, 1);
    expect(find.text('Song 2'), findsOneWidget);
    expect(find.text('Song 1'), findsNothing);
    final left = tester.getTopLeft(find.text('Song 2')).dx;
    expect(left, tester.getTopLeft(swiper).dx);

    await tester.fling(swiper, const Offset(120, 0), 900);
    await tester.pumpAndSettle();
    await tester.fling(swiper, const Offset(120, 0), 900);
    await tester.pumpAndSettle();
    // Around the beginning of the queue to its end.
    expect(index, 2);
    expect(find.text('Song 3'), findsOneWidget);
  });

  testWidgets('a song that does not change is brought back', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 50,
            child: SongSwiper(
              song: _song(1),
              index: 0,
              previous: _song(2),
              next: _song(2),
              onPrevious: () {},
              onNext: () {},
              builder: (song, {required isCurrent}) =>
                  SizedBox.expand(child: Text(song.name)),
            ),
          ),
        ),
      ),
    );
    final swiper = find.byType(SongSwiper);
    await tester.fling(swiper, const Offset(-120, 0), 900);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Song 1')).dx,
      tester.getTopLeft(swiper).dx,
    );
  });

  testWidgets('open pages follow the font size of the system', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    late double rowScale;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppleMusicTheme.light(),
        builder: (context, child) => PhoneTextScale(child: child!),
        home: Builder(
          builder: (context) {
            rowScale = textScaleOf(context);
            return const Center(
              child: Text('abc', style: TextStyle(fontSize: 20, height: 1)),
            );
          },
        ),
      ),
    );
    double height() => tester.getSize(find.text('abc')).height;
    expect(height(), closeTo(22, 0.5));

    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await tester.pumpAndSettle();
    expect(height(), closeTo(28.6, 0.5));
    expect(rowScale, closeTo(1.43, 0.01));

    // Accessibility sizes are far larger. Song names have to fit somehow.
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    await tester.pumpAndSettle();
    expect(height(), closeTo(33, 0.5));
  });
}
