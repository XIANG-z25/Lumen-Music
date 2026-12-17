import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/music_platform_service.dart';
import '../core/recommend/music_taste.dart';
import '../core/recommend/song_mixer.dart';
import '../models/music_models.dart';
import 'library_provider.dart';
import 'settings_provider.dart';

/// Picks the selection shown today; [refresh] asks for a different one.
class RecommendSeed extends Notifier<int> {
  @override
  int build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  static const int _step = 100003;

  void refresh() => state += _step;

  /// How often the listener asked for another selection.
  static int refreshesIn(int seed) => seed ~/ _step;
}

final recommendSeedProvider =
    NotifierProvider<RecommendSeed, int>(RecommendSeed.new);

/// The chosen tastes, notifying only when the choice itself changes.
final tastesProvider = Provider<List<MusicTaste>>((ref) {
  final ids = ref.watch(
    settingsProvider.select((s) => s.tastes.map((t) => t.id).join(',')),
  );
  return MusicTaste.listFromIds(ids.split(','));
});

/// Platforms to ask, best covered first: NetEase sorts new songs by language
/// and has playlists for every style, the others mostly have charts.
final recommendPlatformsProvider = Provider<List<MusicPlatform>>((ref) {
  final aggregationMode =
      ref.watch(settingsProvider.select((s) => s.aggregationMode));
  if (!aggregationMode) return [ref.watch(effectivePlatformProvider)];
  final loggedIn = ref.watch(loggedInPlatformsProvider);
  return [
    for (final platform in MusicPlatform.values)
      if (loggedIn.isEmpty || loggedIn.contains(platform)) platform,
  ];
});

/// First answer that is not empty. Throws only when every platform failed.
Future<List<T>> _firstFrom<T>(
  List<MusicPlatform> platforms,
  Future<List<T>> Function(MusicPlatform) load,
) async {
  Object? error;
  for (final platform in platforms) {
    try {
      final items = await load(platform);
      if (items.isNotEmpty) return items;
      error = null;
    } catch (e) {
      error = e;
    }
  }
  if (error != null) throw error;
  return const [];
}

/// The page offers a retry button instead of retrying behind the scenes.
Duration? _noRetry(int count, Object error) => null;

final _chartsProvider =
    FutureProvider.family<List<PlaylistItem>, MusicPlatform>(
  (ref, platform) => MusicPlatformService.instance.getTopLists(platform),
  retry: _noRetry,
);

final _tastePlaylistsOnProvider = FutureProvider.family<List<PlaylistItem>,
    (MusicPlatform, MusicTaste)>(
  (ref, key) {
    final (platform, taste) = key;
    final service = MusicPlatformService.instance;
    return platform == MusicPlatform.netease
        ? service.netease.getCategoryPlaylists(taste.neteaseCategory)
        : service.searchPlaylists(platform, taste.label);
  },
  retry: _noRetry,
);

/// Songs of one taste: new releases where the platform sorts them by language,
/// otherwise its chart, otherwise a popular playlist.
final tasteSongsProvider =
    FutureProvider.family<List<SongItem>, MusicTaste>((ref, taste) {
  final service = MusicPlatformService.instance;
  return _firstFrom(ref.watch(recommendPlatformsProvider), (platform) async {
    final area = taste.neteaseArea;
    if (platform == MusicPlatform.netease && area != null) {
      return service.netease.getNewSongsByArea(area);
    }
    final source =
        taste.chartIn(await ref.read(_chartsProvider(platform).future)) ??
            (await ref.read(
              _tastePlaylistsOnProvider((platform, taste)).future,
            ))
                .firstOrNull;
    if (source == null) return const [];
    return (await service.getPlaylistDetail(source.toTarget())).tracks;
  });
}, retry: _noRetry);

final tastePlaylistsProvider =
    FutureProvider.family<List<PlaylistItem>, MusicTaste>((ref, taste) {
  return _firstFrom(
    ref.watch(recommendPlatformsProvider),
    (platform) =>
        ref.read(_tastePlaylistsOnProvider((platform, taste)).future),
  );
}, retry: _noRetry);

/// Waits for all [loads] and leaves out the failed ones, unless all failed.
Future<List<List<T>>> _available<T>(Iterable<Future<List<T>>> loads) async {
  Object? error;
  final lists = await Future.wait([
    for (final load in loads)
      load.then<List<T>?>((v) => v).catchError((Object e) {
        error = e;
        return null;
      }),
  ]);
  final loaded = lists.nonNulls.toList();
  if (loaded.isEmpty && error != null) throw error!;
  return loaded;
}

/// New songs of one language, or of all chosen ones when the argument is null.
final newReleasesProvider =
    FutureProvider.family<List<SongItem>, MusicTaste?>((ref, taste) async {
  final muted = ref.watch(mutedArtistKeysProvider);
  final refreshes =
      RecommendSeed.refreshesIn(ref.watch(recommendSeedProvider));
  // The lists are sorted by relevance, so a refresh moves on to what follows.
  List<SongItem> advance(List<SongItem> songs, int step) {
    if (songs.isEmpty) return songs;
    final start = refreshes * step % songs.length;
    return [...songs.skip(start), ...songs.take(start)];
  }

  if (taste != null) {
    final songs = await ref.watch(tasteSongsProvider(taste).future);
    return mixSongs([advance(songs, 24)], perArtist: 2, muted: muted);
  }
  final tastes = ref.watch(tastesProvider);
  final languages = tastes.where((t) => t.isLanguage).toList();
  final sources = await _available([
    for (final t in languages.isEmpty ? tastes : languages)
      ref.watch(tasteSongsProvider(t).future),
  ]);
  return mixSongs(
    [for (final songs in sources) advance(songs, 12)],
    limit: 60,
    muted: muted,
  );
}, retry: _noRetry);

/// A varied queue: every chosen taste in turn, plus the platforms' personal
/// picks, with each artist at most once.
final tasteMixProvider = FutureProvider<List<SongItem>>((ref) async {
  final seed = ref.watch(recommendSeedProvider);
  final muted = ref.watch(mutedArtistKeysProvider);
  final tastes = ref.watch(tastesProvider);
  final daily = ref.watch(
    listenNowProvider.selectAsync((data) => data.dailySongs),
  );
  final sources = await _available([
    for (final taste in tastes) ref.watch(tasteSongsProvider(taste).future),
    if (ref.watch(loggedInPlatformsProvider).isNotEmpty) daily,
  ]);
  return mixSongs(
    [
      for (final (i, songs) in sources.indexed)
        songs.take(60).toList()..shuffle(Random(seed * 31 + i)),
    ],
    limit: 60,
    muted: muted,
  );
}, retry: _noRetry);

/// Personal playlist recommendations mixed with popular ones of each taste.
final homePlaylistsProvider = FutureProvider<List<PlaylistItem>>((ref) async {
  final seed = ref.watch(recommendSeedProvider);
  final sources = await _available([
    ref.watch(
      listenNowProvider.selectAsync((data) => data.personalizedPlaylists),
    ),
    for (final (i, taste) in ref.watch(tastesProvider).indexed)
      ref.watch(tastePlaylistsProvider(taste).future).then(
            (list) => list.toList()..shuffle(Random(seed * 31 + i)),
          ),
  ]);
  return interleaveUnique(sources, (p) => p.toTarget()).take(20).toList();
}, retry: _noRetry);

/// A list of songs put together by the app rather than by a platform.
enum SongMix {
  taste('mix', '你的混搭'),
  daily('daily', '每日推荐'),
  newReleases('new', '新歌速递');

  const SongMix(this.id, this.title);
  final String id;
  final String title;
}

/// Identifies a page for a [SongMix], optionally narrowed to one taste.
typedef SongMixKey = ({SongMix mix, MusicTaste? taste});

String songMixTitle(SongMixKey key) => switch (key) {
      (mix: SongMix.newReleases, taste: final taste?) => '${taste.label}新歌',
      _ => key.mix.title,
    };

final songMixProvider =
    FutureProvider.family<List<SongItem>, SongMixKey>((ref, key) {
  return switch (key.mix) {
    SongMix.taste => ref.watch(tasteMixProvider.future),
    SongMix.daily =>
      ref.watch(listenNowProvider.selectAsync((data) => data.dailySongs)),
    SongMix.newReleases => ref.watch(newReleasesProvider(key.taste).future),
  };
}, retry: _noRetry);

/// Loads everything on the home page again with a different selection.
void refreshRecommendations(WidgetRef ref) {
  ref.read(recommendSeedProvider.notifier).refresh();
  ref
    ..invalidate(listenNowProvider)
    ..invalidate(tasteSongsProvider)
    ..invalidate(_chartsProvider)
    ..invalidate(_tastePlaylistsOnProvider)
    ..invalidate(tastePlaylistsProvider);
}
