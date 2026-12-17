import 'package:flutter/foundation.dart';

import '../core/recommend/music_taste.dart';
import '../models/music_models.dart';
import 'navigation_provider.dart';
import 'recommend_provider.dart';

/// The page a song was put in the queue from, to find the way back to it.
@immutable
class QueueSource {
  final AppSection section;

  /// Playlist, album or artist.
  final MediaTarget? target;
  final SongMixKey? mix;

  const QueueSource(this.section, {this.target, this.mix});

  QueueSource.playlist(PlaylistItem playlist)
      : this(AppSection.playlist, target: playlist.toTarget());

  QueueSource.album(AlbumItem album)
      : this(AppSection.album, target: album.toTarget());

  QueueSource.mix(SongMix mix, {MusicTaste? taste})
      : this(AppSection.mix, mix: (mix: mix, taste: taste));

  /// `null` for pages that are not a list of songs, such as the search.
  static QueueSource? ofPage(NavigationState nav) => switch (nav.section) {
        // What lies below the player has nothing to do with its songs.
        _ when nav.showLyricsOverlay => null,
        AppSection.playlist || AppSection.favorites => _of(
            AppSection.playlist,
            nav.selectedPlaylistTarget,
          ),
        AppSection.album => _of(AppSection.album, nav.selectedAlbumTarget),
        AppSection.artist => _of(AppSection.artist, nav.selectedArtistTarget),
        AppSection.mix => QueueSource(AppSection.mix, mix: nav.selectedMix),
        AppSection.taste => QueueSource.mix(
            SongMix.newReleases,
            taste: nav.selectedTaste,
          ),
        AppSection.recentPlayed ||
        AppSection.localMusic ||
        AppSection.cloudDrive =>
          QueueSource(nav.section),
        _ => null,
      };

  static QueueSource? _of(AppSection section, MediaTarget? target) =>
      target == null ? null : QueueSource(section, target: target);

  String get kind => switch (section) {
        AppSection.album => '专辑',
        AppSection.artist => '歌手',
        _ => '歌单',
      };

  String get title => switch (section) {
        AppSection.recentPlayed => '最近播放',
        AppSection.localMusic => '本地音乐',
        AppSection.cloudDrive => '我的云盘',
        AppSection.mix when mix != null => songMixTitle(mix!),
        _ => target?.title ?? kind,
      };

  @override
  bool operator ==(Object other) =>
      other is QueueSource &&
      other.section == section &&
      other.target == target &&
      other.mix == mix;

  @override
  int get hashCode => Object.hash(section, target, mix);
}
