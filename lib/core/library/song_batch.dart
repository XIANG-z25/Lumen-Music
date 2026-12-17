import '../../models/music_models.dart';

final _punctuation = RegExp(r'[\s()（）\[\]【】《》「」\-—·・,，.。!！?？~～:：/&]');

String _plain(String text) => text.toLowerCase().replaceAll(_punctuation, '');

bool _overlaps(String a, String b) =>
    a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));

/// Whether two platforms' entries stand for the same recording, going by title
/// and artist.
bool isSameSong(SongItem a, SongItem b) =>
    _overlaps(_plain(a.name), _plain(b.name)) &&
    a.artists.any(
      (x) => b.artists.any((y) => _overlaps(_plain(x.name), _plain(y.name))),
    );

/// Turns [songs] into a list that can be saved on [platform], in the same
/// order and without those in [known] (see [SongItem.uniqueKey]).
///
/// Songs from elsewhere go through [findSubstitute]. The ones without an
/// equivalent are counted as missing rather than replaced with something else.
Future<({List<SongItem> songs, int missing})> collectForPlatform(
  List<SongItem> songs,
  MusicPlatform platform, {
  Set<String> known = const {},
  required Future<SongItem?> Function(SongItem song, MusicPlatform platform)
      findSubstitute,
  int parallel = 4,
}) async {
  Future<SongItem?> resolve(SongItem song) async {
    if (song.isLocal || !song.hasIdentity) return null;
    if (song.platform == platform) return song;
    try {
      final match = await findSubstitute(song, platform);
      return match != null && isSameSong(song, match) ? match : null;
    } catch (_) {
      return null;
    }
  }

  final resolved = <SongItem?>[];
  for (var i = 0; i < songs.length; i += parallel) {
    resolved.addAll(
      await Future.wait(songs.skip(i).take(parallel).map(resolve)),
    );
  }
  final seen = {...known};
  return (
    songs: [
      for (final song in resolved.nonNulls)
        if (seen.add(song.uniqueKey)) song,
    ],
    missing: resolved.where((song) => song == null).length,
  );
}
