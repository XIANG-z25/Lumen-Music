import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/recommend/music_taste.dart';
import '../../models/music_models.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/queue_source.dart';
import '../../providers/recommend_provider.dart';
import '../system/app_paths.dart';

/// The queue as it was, to carry on from where the app was closed.
class PlaybackSession {
  final List<SongItem> queue;

  /// The order before shuffling; empty when the queue is not shuffled.
  final List<SongItem> unshuffled;
  final Map<String, QueueSource> sources;
  final bool shuffled;

  /// The name of the repeat mode.
  final String repeatMode;
  final int index;
  final Duration position;

  const PlaybackSession({
    required this.queue,
    this.unshuffled = const [],
    this.sources = const {},
    this.shuffled = false,
    this.repeatMode = 'all',
    this.index = 0,
    this.position = Duration.zero,
  });

  SongItem? get song =>
      index >= 0 && index < queue.length ? queue[index] : null;
}

/// Where the session is kept. The queue changes rarely and can be long, the
/// place in it changes all the time, so they are written to separate files.
class PlaybackSessionStore {
  PlaybackSessionStore._();

  static const _queueName = 'playback_queue.json';
  static const _placeName = 'playback_place.json';

  @visibleForTesting
  static Future<Directory?> Function() directory = AppPaths.getDataDir;

  static Future<File?> _file(String name) async {
    final dir = await directory();
    return dir == null ? null : File(AppPaths.join(dir.path, name));
  }

  static Future<void> _write(String name, Map<String, dynamic> data) async {
    final file = await _file(name);
    if (file == null) return;
    // Written aside first, so that a kill halfway leaves the old file whole.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(file.path);
  }

  static Future<void> saveQueue({
    required List<SongItem> queue,
    required List<SongItem> unshuffled,
    required Map<String, QueueSource> sources,
    required bool shuffled,
    required String repeatMode,
  }) async {
    final distinct = <QueueSource>[];
    final songSources = <String, int>{};
    for (final entry in sources.entries) {
      var i = distinct.indexOf(entry.value);
      if (i == -1) {
        distinct.add(entry.value);
        i = distinct.length - 1;
      }
      songSources[entry.key] = i;
    }
    await _write(_queueName, {
      'version': 1,
      'queue': [for (final song in queue) song.toJson()],
      if (shuffled)
        'unshuffled': [for (final song in unshuffled) song.toJson()],
      'sources': [for (final source in distinct) _sourceToJson(source)],
      'songSources': songSources,
      'shuffled': shuffled,
      'repeatMode': repeatMode,
    });
  }

  static Future<void> savePlace({
    required SongItem? song,
    required int index,
    required Duration position,
  }) => _write(_placeName, {
    'key': song?.uniqueKey,
    'index': index,
    'positionMs': position.inMilliseconds,
  });

  static Future<PlaybackSession?> load() async {
    try {
      final queueFile = await _file(_queueName);
      if (queueFile == null || !await queueFile.exists()) return null;
      final data = jsonDecode(await queueFile.readAsString());
      if (data is! Map<String, dynamic>) return null;
      final queue = _songs(data['queue']);
      if (queue.isEmpty) return null;

      final sourceList = [
        for (final raw in data['sources'] as List? ?? const [])
          raw is Map<String, dynamic> ? _sourceFromJson(raw) : null,
      ];
      final sources = <String, QueueSource>{};
      final songSources = data['songSources'];
      if (songSources is Map) {
        for (final MapEntry(:key, :value) in songSources.entries) {
          if (value is int && value >= 0 && value < sourceList.length) {
            final source = sourceList[value];
            if (source != null) sources[key.toString()] = source;
          }
        }
      }

      var index = 0;
      var position = Duration.zero;
      final placeFile = await _file(_placeName);
      if (placeFile != null && await placeFile.exists()) {
        final place = jsonDecode(await placeFile.readAsString());
        if (place is Map<String, dynamic>) {
          index = _findIndex(queue, place['key']?.toString(), place['index']);
          position = Duration(
            milliseconds: (place['positionMs'] as num?)?.toInt() ?? 0,
          );
        }
      }
      final song = queue[index];
      // Near the end there is nothing left to listen to.
      if (position.isNegative ||
          (song.duration > Duration.zero &&
              position > song.duration - const Duration(seconds: 3))) {
        position = Duration.zero;
      }

      final shuffled = data['shuffled'] == true;
      return PlaybackSession(
        queue: queue,
        unshuffled: shuffled ? _songs(data['unshuffled']) : const [],
        sources: sources,
        shuffled: shuffled,
        repeatMode: data['repeatMode']?.toString() ?? 'all',
        index: index,
        position: position,
      );
    } catch (_) {
      return null;
    }
  }

  static int _findIndex(List<SongItem> queue, String? key, Object? index) {
    if (index is int &&
        index >= 0 &&
        index < queue.length &&
        (key == null || queue[index].uniqueKey == key)) {
      return index;
    }
    final found = queue.indexWhere((s) => s.uniqueKey == key);
    return found == -1 ? 0 : found;
  }

  static List<SongItem> _songs(Object? raw) => [
    for (final item in raw as List? ?? const [])
      if (item is Map<String, dynamic>) SongItem.fromJson(item),
  ];

  static Map<String, dynamic> _sourceToJson(QueueSource source) => {
    'section': source.section.name,
    if (source.target case final target?)
      'target': {
        'platform': target.platform.code,
        'id': target.id,
        'sourceId': ?target.sourceId,
        'dirId': target.dirId,
        'listId': target.listId,
        'title': ?target.title,
        'coverUrl': ?target.coverUrl,
        'isChart': target.isChart,
        'isLikedPlaylist': target.isLikedPlaylist,
      },
    if (source.mix case final mix?)
      'mix': {'mix': mix.mix.name, 'taste': ?mix.taste?.name},
  };

  static QueueSource? _sourceFromJson(Map<String, dynamic> json) {
    final section = AppSection.values.asNameMap()[json['section']];
    if (section == null) return null;
    MediaTarget? target;
    if (json['target'] case final Map<String, dynamic> t) {
      target = MediaTarget(
        platform: MusicPlatform.fromCode(t['platform']?.toString()),
        id: (t['id'] as num?)?.toInt() ?? 0,
        sourceId: t['sourceId']?.toString(),
        dirId: (t['dirId'] as num?)?.toInt() ?? 0,
        listId: (t['listId'] as num?)?.toInt() ?? 0,
        title: t['title']?.toString(),
        coverUrl: t['coverUrl']?.toString(),
        isChart: t['isChart'] == true,
        isLikedPlaylist: t['isLikedPlaylist'] == true,
      );
    }
    SongMixKey? mix;
    if (json['mix'] case final Map<String, dynamic> m) {
      final kind = SongMix.values.asNameMap()[m['mix']];
      if (kind != null) {
        mix = (mix: kind, taste: MusicTaste.values.asNameMap()[m['taste']]);
      }
    }
    return QueueSource(section, target: target, mix: mix);
  }
}
