import 'dart:math';

import '../../models/music_models.dart';

/// Comparable form of an artist name, shared by all platforms.
String artistKey(String name) => name.trim().toLowerCase();

/// Credits that stand for nobody in particular.
const Set<String> _placeholders = {'', '未知歌手', '群星', 'various artists'};

Iterable<String> _artistKeys(SongItem song) => song.artists
    .map((a) => artistKey(a.name))
    .where((k) => !_placeholders.contains(k));

/// Whether any of the song's artists is in [muted] (see [artistKey]).
bool isMutedSong(SongItem song, Set<String> muted) =>
    muted.isNotEmpty && _artistKeys(song).any(muted.contains);

/// Takes songs from [sources] in turn, so that no source and no artist
/// dominates the result.
///
/// An artist appears at most [perArtist] times, and a song released on several
/// platforms only once. With [keepRest], songs above the limit are moved to the
/// end instead of being left out. Songs by [muted] artists are always left out.
List<SongItem> mixSongs(
  List<List<SongItem>> sources, {
  int perArtist = 1,
  int? limit,
  Set<String> muted = const {},
  bool keepRest = false,
}) {
  final result = <SongItem>[];
  final rest = <SongItem>[];
  final seen = <String>{};
  final countByArtist = <String, int>{};
  final positions = List<int>.filled(sources.length, 0);

  bool isFull() => limit != null && result.length >= limit;

  bool take(SongItem song) {
    final artists = _artistKeys(song).toList();
    final title = song.name.trim().toLowerCase();
    if (!seen.add('$title|${artists.firstOrNull ?? ''}')) return false;
    if (artists.any(muted.contains)) return false;
    if (artists.any((a) => (countByArtist[a] ?? 0) >= perArtist)) {
      rest.add(song);
      return false;
    }
    for (final artist in artists) {
      countByArtist[artist] = (countByArtist[artist] ?? 0) + 1;
    }
    result.add(song);
    return true;
  }

  var exhausted = false;
  while (!exhausted && !isFull()) {
    exhausted = true;
    for (var i = 0; i < sources.length && !isFull(); i++) {
      while (positions[i] < sources[i].length) {
        exhausted = false;
        if (take(sources[i][positions[i]++])) break;
      }
    }
  }
  if (!keepRest) return result;
  final all = [...result, ...rest];
  return limit == null ? all : all.take(limit).toList();
}

/// Takes items from [lists] in turn, skipping those whose [key] came before.
List<T> interleaveUnique<T>(List<List<T>> lists, Object Function(T) key) {
  final seen = <Object>{};
  final result = <T>[];
  final longest = lists.fold(0, (n, l) => max(n, l.length));
  for (var i = 0; i < longest; i++) {
    for (final list in lists) {
      if (i < list.length && seen.add(key(list[i]))) result.add(list[i]);
    }
  }
  return result;
}
