import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lumen_music/core/recommend/music_taste.dart';
import 'package:lumen_music/models/music_models.dart';
import 'package:lumen_music/providers/library_provider.dart';
import 'package:lumen_music/providers/player_provider.dart';
import 'package:lumen_music/providers/recommend_provider.dart';
import 'package:lumen_music/providers/settings_provider.dart';
import 'package:lumen_music/theme/apple_music_theme.dart';
import 'package:lumen_music/ui/pages/mobile_home_page.dart';

class _IdlePlayer extends PlayerNotifier {
  @override
  PlayerState build() => const PlayerState();
}

Future<void> _pumpHome(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(393, 786)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerProvider.overrideWith(_IdlePlayer.new),
        listenNowProvider.overrideWith(
          (ref) async => const ListenNowData(
            personalizedPlaylists: [],
            dailySongs: [],
          ),
        ),
        tasteSongsProvider.overrideWith(
          (ref, taste) async => [
            for (var i = 0; i < 12; i++)
              SongItem(
                id: taste.index * 100 + i,
                name: '${taste.label}歌 $i',
                artists: [ArtistItem(id: 0, name: '${taste.label}歌手 $i')],
                album: const AlbumItem(id: 0, name: '', picUrl: ''),
                duration: const Duration(minutes: 3),
              ),
          ],
        ),
        tastePlaylistsProvider.overrideWith(
          (ref, taste) async => [
            for (var i = 0; i < 12; i++)
              PlaylistItem(
                id: taste.index * 100 + i,
                name: '${taste.label}歌单 $i',
                coverImgUrl: '',
              ),
          ],
        ),
      ],
      child: MaterialApp(
        theme: AppleMusicTheme.dark(),
        home: const Scaffold(body: MobileHomePage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('closing the taste sheet applies the choice to the page',
      (tester) async {
    await _pumpHome(tester);
    expect(find.text('华语 · 欧美 · 日语 · 韩语'), findsOneWidget);

    await tester.tap(find.text('口味'));
    await tester.pumpAndSettle();
    // The shelf below has a chip with the same name.
    await tester.tap(find.text('华语').last);
    await tester.tap(find.text('轻音乐'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MobileHomePage)),
    );
    expect(container.read(settingsProvider).tastes, [
      MusicTaste.western,
      MusicTaste.japanese,
      MusicTaste.korean,
      MusicTaste.instrumental,
    ]);
    expect(find.text('欧美 · 日语 · 韩语 · 轻音乐'), findsOneWidget);
  });

  testWidgets('shelves start at their first card however far the page scrolled',
      (tester) async {
    await _pumpHome(tester);
    for (var i = 0; i < 12; i++) {
      await tester.drag(
        find.byType(MobileHomePage),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      for (final state in tester.stateList<ScrollableState>(
        find.byType(Scrollable),
      )) {
        if (state.position.axis == Axis.horizontal) {
          expect(state.position.pixels, 0);
        }
      }
    }
    expect(find.text('调整推荐口味'), findsOneWidget);
  });
}
