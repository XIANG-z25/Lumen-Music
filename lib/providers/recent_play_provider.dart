import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/system/app_paths.dart';
import '../../models/music_models.dart';

class RecentPlayEntry {
  final SongItem song;
  final DateTime playedAt;

  const RecentPlayEntry({required this.song, required this.playedAt});

  Map<String, dynamic> toJson() => {
        'song': song.toJson(),
        'playedAt': playedAt.toIso8601String(),
      };

  factory RecentPlayEntry.fromJson(Map<String, dynamic> json) {
    final songJson = json['song'] as Map<String, dynamic>? ?? const {};
    return RecentPlayEntry(
      song: SongItem.fromJson(songJson),
      playedAt: DateTime.tryParse(json['playedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class RecentPlayNotifier extends Notifier<List<RecentPlayEntry>> {
  static const int _maxEntries = 100;
  static const String _prefsKey = 'recent_play_history';

  @override
  List<RecentPlayEntry> build() {
    Future.microtask(_load);
    return const [];
  }

  Future<File?> _getHistoryFile() async {
    if (!(Platform.isWindows || Platform.isAndroid || Platform.isIOS)) {
      return null;
    }
    try {
      final dir = await AppPaths.getDataDir();
      if (dir == null) return null;
      return File(AppPaths.join(dir.path, 'recent_history.json'));
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    try {
      String? raw;
      if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
        final file = await _getHistoryFile();
        if (file != null && await file.exists()) {
          raw = await file.readAsString();
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(_prefsKey);
      }
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final list = decoded
            .whereType<Map<String, dynamic>>()
            .map(RecentPlayEntry.fromJson)
            .where((e) => e.song.hasIdentity)
            .toList();
        state = list;
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final encoded = jsonEncode(state.map((e) => e.toJson()).toList());
      if (Platform.isWindows || Platform.isAndroid || Platform.isIOS) {
        final file = await _getHistoryFile();
        if (file != null) {
          await file.writeAsString(encoded);
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefsKey, encoded);
      }
    } catch (_) {}
  }

  Future<void> recordPlay(SongItem song) async {
    if (!song.hasIdentity) return;
    final key = song.uniqueKey;
    final next = state.where((e) => e.song.uniqueKey != key).toList();
    next.insert(0, RecentPlayEntry(song: song, playedAt: DateTime.now()));
    if (next.length > _maxEntries) {
      next.removeRange(_maxEntries, next.length);
    }
    state = next;
    await _persist();
  }

  Future<void> clearHistory() async {
    state = const [];
    await _persist();
  }
}

final recentPlayProvider =
    NotifierProvider<RecentPlayNotifier, List<RecentPlayEntry>>(
  RecentPlayNotifier.new,
);

/// Merged view combining local persisted play history and optional NetEase
/// cloud recent plays (deduplicated by song ID, local plays first).
final recentPlayedSongsProvider = Provider<List<SongItem>>((ref) {
  final localEntries = ref.watch(recentPlayProvider);
  final seen = <int>{};
  final merged = <SongItem>[];
  for (final e in localEntries) {
    if (seen.add(e.song.id)) {
      merged.add(e.song);
    }
  }
  return merged;
});

/// Lightweight controller helper for recording from PlayerNotifier.
extension RecentPlayRecorder on Ref {
  void recordSongPlayed(SongItem song) {
    unawaited(read(recentPlayProvider.notifier).recordPlay(song));
  }
}
