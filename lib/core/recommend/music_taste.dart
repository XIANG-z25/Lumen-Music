import 'package:flutter/painting.dart' show Color;

import '../../models/music_models.dart';

/// A language or style the listener can ask recommendations for.
enum MusicTaste {
  mandarin(
    'mandarin',
    '华语',
    neteaseArea: 7,
    chartWords: ['内地榜', '华语'],
    colorValue: 0xFFE4506A,
  ),
  western(
    'western',
    '欧美',
    neteaseArea: 96,
    chartWords: ['欧美', '美国', 'Billboard', '英国'],
    colorValue: 0xFF4A86F0,
  ),
  japanese(
    'japanese',
    '日语',
    neteaseArea: 8,
    chartWords: ['日语', '日本'],
    colorValue: 0xFFEC7FA2,
  ),
  korean(
    'korean',
    '韩语',
    neteaseArea: 16,
    chartWords: ['韩语', '韩国'],
    colorValue: 0xFF8C72EC,
  ),
  cantonese(
    'cantonese',
    '粤语',
    chartWords: ['粤语', '香港'],
    colorValue: 0xFFD4943F,
  ),
  hiphop(
    'hiphop',
    '说唱',
    chartWords: ['全球说唱', '说唱'],
    colorValue: 0xFFE8743B,
  ),
  electronic(
    'electronic',
    '电子',
    chartWords: ['电音', '电子', 'DJ'],
    colorValue: 0xFF1FA5BC,
  ),
  rnb(
    'rnb',
    'R&B',
    neteaseCategory: 'R&B/Soul',
    colorValue: 0xFFAE5FC6,
  ),
  rock(
    'rock',
    '摇滚',
    chartWords: ['摇滚'],
    colorValue: 0xFFD4483C,
  ),
  folk(
    'folk',
    '民谣',
    chartWords: ['民谣'],
    colorValue: 0xFF68A04A,
  ),
  jazz('jazz', '爵士', colorValue: 0xFF4F72A8),
  classical(
    'classical',
    '古典',
    chartWords: ['古典'],
    colorValue: 0xFFA38858,
  ),
  anime(
    'anime',
    '动漫',
    neteaseCategory: 'ACG',
    chartWords: ['ACG榜', '动漫'],
    colorValue: 0xFF33AE9B,
  ),
  soundtrack(
    'soundtrack',
    '影视原声',
    chartWords: ['影视'],
    colorValue: 0xFF5F70DE,
  ),
  instrumental('instrumental', '轻音乐', colorValue: 0xFF58A87C);

  const MusicTaste(
    this.id,
    this.label, {
    this.neteaseArea,
    String? neteaseCategory,
    this.chartWords = const [],
    required this.colorValue,
  }) : neteaseCategory = neteaseCategory ?? label;

  final String id;
  final String label;

  /// NetEase area of newly released songs; only languages have one.
  final int? neteaseArea;
  final String neteaseCategory;

  /// Parts of chart names, best match first.
  final List<String> chartWords;
  final int colorValue;

  Color get color => Color(colorValue);

  /// Has a list of new releases rather than only charts and playlists.
  bool get isLanguage => neteaseArea != null;

  static const List<MusicTaste> defaults = [
    mandarin,
    western,
    japanese,
    korean,
  ];

  static MusicTaste? fromId(String? id) {
    for (final taste in values) {
      if (taste.id == id) return taste;
    }
    return null;
  }

  /// Keeps the order of [values], so chips do not move when one is toggled.
  static List<MusicTaste> listFromIds(Object? ids) {
    if (ids is! List) return defaults;
    final wanted = ids.map((e) => e.toString()).toSet();
    final known = [
      for (final taste in values)
        if (wanted.contains(taste.id)) taste,
    ];
    return known.isEmpty ? defaults : known;
  }

  /// The chart that fits best, or `null` when the platform has none.
  PlaylistItem? chartIn(List<PlaylistItem> charts) {
    for (final word in chartWords) {
      for (final chart in charts) {
        if (chart.name.contains(word)) return chart;
      }
    }
    return null;
  }
}
