import 'dart:math';

import '../../models/music_models.dart';

/// A queue together with the position of the current song in it.
typedef QueueOrder = ({List<SongItem> songs, int current});

/// Puts the current song first and the others behind it in random order.
QueueOrder shuffleQueue(List<SongItem> songs, int current, [Random? random]) {
  if (current < 0 || current >= songs.length) {
    return (songs: songs.toList()..shuffle(random), current: current);
  }
  final others = [...songs]..removeAt(current);
  return (songs: [songs[current], ...others..shuffle(random)], current: 0);
}

/// Undoes [shuffleQueue]: the songs of [shuffled] in the order of [original].
///
/// Songs that were removed in the meantime stay away. Songs that were added
/// still come up right after the current one.
QueueOrder restoreQueue(
  List<SongItem> original,
  List<SongItem> shuffled,
  int current,
) {
  final remaining = {for (final song in shuffled) song.uniqueKey};
  final known = {for (final song in original) song.uniqueKey};
  final songs = [
    for (final song in original)
      if (remaining.contains(song.uniqueKey)) song,
  ];
  final currentKey = current >= 0 && current < shuffled.length
      ? shuffled[current].uniqueKey
      : null;
  songs.insertAll(songs.indexWhere((s) => s.uniqueKey == currentKey) + 1, [
    for (final song in shuffled)
      if (!known.contains(song.uniqueKey)) song,
  ]);
  return (
    songs: songs,
    current: songs.indexWhere((s) => s.uniqueKey == currentKey),
  );
}

/// Moves a song within the queue while the current song keeps playing.
QueueOrder moveInQueue(QueueOrder queue, int from, int to) {
  final songs = [...queue.songs];
  songs.insert(to, songs.removeAt(from));
  var current = queue.current;
  if (from == current) {
    current = to;
  } else {
    if (from < current) current--;
    if (to <= current) current++;
  }
  return (songs: songs, current: current);
}
