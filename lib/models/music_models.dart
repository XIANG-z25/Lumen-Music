enum MusicPlatform {
  netease(
    code: 'W',
    apiId: 'netease',
    label: '网易云音乐',
    shortLabel: '网易云',
    colorValue: 0xFFE60026,
  ),
  qq(
    code: 'Q',
    apiId: 'qq',
    label: 'QQ 音乐',
    shortLabel: 'QQ音乐',
    colorValue: 0xFF14B866,
  ),
  kugou(
    code: 'K',
    apiId: 'kugou',
    label: '酷狗音乐',
    shortLabel: '酷狗',
    colorValue: 0xFF237BFF,
  );

  final String code;
  final String apiId;
  final String label;
  final String shortLabel;
  final int colorValue;

  const MusicPlatform({
    required this.code,
    required this.apiId,
    required this.label,
    required this.shortLabel,
    required this.colorValue,
  });

  static MusicPlatform fromCode(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    return switch (normalized) {
      'q' || 'qq' => MusicPlatform.qq,
      'k' || 'kg' || 'kugou' => MusicPlatform.kugou,
      _ => MusicPlatform.netease,
    };
  }
}

class MediaTarget {
  final MusicPlatform platform;
  final int id;
  final String? sourceId;
  final int dirId;
  final int listId;
  final String? title;
  final String? coverUrl;
  final bool isChart;
  final bool isLikedPlaylist;

  const MediaTarget({
    this.platform = MusicPlatform.netease,
    this.id = 0,
    this.sourceId,
    this.dirId = 0,
    this.listId = 0,
    this.title,
    this.coverUrl,
    this.isChart = false,
    this.isLikedPlaylist = false,
  });

  String get stableKey =>
      '${platform.code}:$id:${sourceId ?? ''}:$dirId:$listId:${isChart ? 1 : 0}:${isLikedPlaylist ? 1 : 0}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaTarget && other.stableKey == stableKey;

  @override
  int get hashCode => stableKey.hashCode;
}

enum AudioQuality {
  standard('standard', '标准', '128 kbps'),
  exhigh('exhigh', '极高', '320 kbps'),
  lossless('lossless', '无损', 'FLAC'),
  hires('hires', 'Hi-Res', '24-bit');

  final String apiValue;
  final String label;
  final String subtitle;

  const AudioQuality(this.apiValue, this.label, this.subtitle);

  static AudioQuality fromApiValue(String? value) {
    return AudioQuality.values.firstWhere(
      (q) => q.apiValue == value,
      orElse: () => AudioQuality.lossless,
    );
  }
}

class SongUrlInfo {
  final String url;
  final String type;
  final int bitrate;
  final int sampleRate;
  final String level;
  final Map<String, String> headers;
  final bool isTrial;

  const SongUrlInfo({
    required this.url,
    required this.type,
    required this.bitrate,
    required this.sampleRate,
    required this.level,
    this.headers = const {},
    this.isTrial = false,
  });

  String get badgeLabel {
    if (level == 'hires' || level == 'jymaster' || level == 'sky') {
      final khz = sampleRate > 0 ? ' ${(sampleRate / 1000).toStringAsFixed(0)}kHz' : '';
      return isTrial ? 'Hi-Res$khz · 试听' : 'Hi-Res$khz';
    }
    if (level == 'lossless' || type.toLowerCase() == 'flac') {
      return isTrial ? '无损 FLAC · 试听' : '无损 FLAC';
    }
    if (level == 'exhigh' || bitrate >= 300000) {
      return isTrial ? '极高 320k · 试听' : '极高 320k';
    }
    return isTrial ? '试听' : '标准';
  }
}

class UserProfile {
  final int userId;
  final String nickname;
  final String avatarUrl;
  final String signature;
  final int vipType;
  final MusicPlatform platform;
  final String? secondaryId;

  const UserProfile({
    required this.userId,
    required this.nickname,
    required this.avatarUrl,
    this.signature = '',
    this.vipType = 0,
    this.platform = MusicPlatform.netease,
    this.secondaryId,
  });

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'signature': signature,
        'vipType': vipType,
        'platform': platform.code,
        if (secondaryId != null) 'secondaryId': secondaryId,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final plat = MusicPlatform.fromCode(json['platform']?.toString());
    return UserProfile(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      nickname: json['nickname']?.toString() ?? '${plat.shortLabel}用户',
      avatarUrl: (json['avatarUrl']?.toString() ?? '').replaceFirst('http://', 'https://'),
      signature: json['signature']?.toString() ?? '',
      vipType: (json['vipType'] as num?)?.toInt() ?? 0,
      platform: plat,
      secondaryId: json['secondaryId']?.toString(),
    );
  }
}

class ArtistItem {
  final int id;
  final String name;
  final String? picUrl;
  final String briefDesc;
  final List<String> alias;
  final int musicSize;
  final int albumSize;
  final MusicPlatform platform;
  final String? sourceId;

  const ArtistItem({
    required this.id,
    required this.name,
    this.picUrl,
    this.briefDesc = '',
    this.alias = const [],
    this.musicSize = 0,
    this.albumSize = 0,
    this.platform = MusicPlatform.netease,
    this.sourceId,
  });

  MediaTarget toTarget() => MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        title: name,
        coverUrl: picUrl,
      );

  bool get hasIdentity => id != 0 || (sourceId?.isNotEmpty ?? false);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (picUrl != null) 'picUrl': picUrl,
        'platform': platform.code,
        if (sourceId != null) 'sourceId': sourceId,
      };

  factory ArtistItem.fromJson(Map<String, dynamic> json) {
    final rawPic = (json['picUrl']?.toString() ?? '').trim();
    final rawImg1v1 = (json['img1v1Url']?.toString() ?? '').trim();
    final chosenPic = rawPic.isNotEmpty ? rawPic : rawImg1v1;
    final rawAlias = (json['alias'] ?? json['alia']) as List<dynamic>? ?? const [];
    final aliasList = rawAlias
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return ArtistItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '未知歌手',
      picUrl: chosenPic.isEmpty
          ? null
          : chosenPic.replaceFirst('http://', 'https://'),
      briefDesc: (json['briefDesc']?.toString() ?? '').trim(),
      alias: aliasList,
      musicSize: (json['musicSize'] as num?)?.toInt() ?? 0,
      albumSize: (json['albumSize'] as num?)?.toInt() ?? 0,
      platform: MusicPlatform.fromCode(json['platform']?.toString()),
      sourceId: json['sourceId']?.toString(),
    );
  }
}

class ArtistIntroSection {
  final String title;
  final String text;

  const ArtistIntroSection({
    required this.title,
    required this.text,
  });
}

class AlbumItem {
  final int id;
  final String name;
  final String picUrl;
  final String artistName;
  final List<ArtistItem> artists;
  final int trackCount;
  final int publishTimeMs;
  final String description;
  final String company;
  final MusicPlatform platform;
  final String? sourceId;
  final String? publishTimeText;

  const AlbumItem({
    required this.id,
    required this.name,
    required this.picUrl,
    this.artistName = '',
    this.artists = const [],
    this.trackCount = 0,
    this.publishTimeMs = 0,
    this.description = '',
    this.company = '',
    this.platform = MusicPlatform.netease,
    this.sourceId,
    this.publishTimeText,
  });

  MediaTarget toTarget() => MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        title: name,
        coverUrl: picUrl,
      );

  bool get hasIdentity => id != 0 || (sourceId?.isNotEmpty ?? false);

  String get publishYear {
    if (publishTimeText != null && publishTimeText!.trim().length >= 4) {
      return publishTimeText!.trim().substring(0, 4);
    }
    if (publishTimeMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(publishTimeMs);
    return dt.year > 1900 ? '${dt.year}' : '';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'picUrl': picUrl,
        'platform': platform.code,
        if (sourceId != null) 'sourceId': sourceId,
      };

  factory AlbumItem.fromJson(Map<String, dynamic> json) {
    final plat = MusicPlatform.fromCode(json['platform']?.toString());
    final rawArtists = json['artists'] as List<dynamic>? ?? const [];
    final parsedArtists = rawArtists
        .whereType<Map<String, dynamic>>()
        .map((a) => ArtistItem.fromJson({'platform': plat.code, ...a}))
        .where((a) => a.name.isNotEmpty)
        .toList();
    final rawSingleArtist = json['artist'];
    if (parsedArtists.isEmpty && rawSingleArtist is Map<String, dynamic>) {
      final single = ArtistItem.fromJson({'platform': plat.code, ...rawSingleArtist});
      if (single.name.isNotEmpty) {
        parsedArtists.add(single);
      }
    }
    final artistNames = parsedArtists.map((a) => a.name).toList();
    final primaryArtist =
        (json['artist'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
    final desc = (json['description']?.toString() ?? '').trim();
    final brief = (json['briefDesc']?.toString() ?? '').trim();

    return AlbumItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '未知专辑',
      picUrl: (json['picUrl'] ?? json['blurPicUrl'] ?? '')
          .toString()
          .replaceFirst('http://', 'https://'),
      artistName: artistNames.isNotEmpty
          ? artistNames.join(' / ')
          : primaryArtist,
      artists: parsedArtists,
      trackCount: (json['size'] as num?)?.toInt() ?? 0,
      publishTimeMs: (json['publishTime'] as num?)?.toInt() ?? 0,
      description: desc.isNotEmpty ? desc : brief,
      company: (json['company']?.toString() ?? '').trim(),
      platform: plat,
      sourceId: json['sourceId']?.toString(),
      publishTimeText: json['publishTimeText']?.toString(),
    );
  }
}

class SongItem {
  final int id;
  final String name;
  final List<ArtistItem> artists;
  final AlbumItem album;
  final Duration duration;
  final int fee;
  final String? localPath;
  final MusicPlatform platform;
  final String? sourceId;
  final String? mediaMid;
  final String? hash;
  final int songType;
  final int mixSongId;
  final int fileId;
  final bool isCloudTrack;

  /// Translated title, or what else the platform adds to the title.
  final String? nameNote;

  /// The best quality on offer, if it is better than usual.
  final String? qualityTag;

  const SongItem({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.duration,
    this.fee = 0,
    this.localPath,
    this.platform = MusicPlatform.netease,
    this.sourceId,
    this.mediaMid,
    this.hash,
    this.songType = 0,
    this.mixSongId = 0,
    this.fileId = 0,
    this.isCloudTrack = false,
    this.nameNote,
    this.qualityTag,
  });

  bool get isLocal => localPath != null && localPath!.isNotEmpty;

  String get uniqueKey {
    if (isLocal) return 'L:$localPath';
    return '${platform.code}:${hash?.isNotEmpty == true ? hash : (sourceId?.isNotEmpty == true ? sourceId : id)}';
  }

  bool get hasIdentity =>
      isLocal ||
      id != 0 ||
      (sourceId?.isNotEmpty ?? false) ||
      (hash?.isNotEmpty ?? false);

  String get artistNames =>
      artists.isEmpty ? '未知歌手' : artists.map((a) => a.name).join(' / ');

  String get coverUrl => album.picUrl;

  bool get isVipOnly => fee == 1;

  SongItem copyWith({
    int? id,
    String? name,
    List<ArtistItem>? artists,
    AlbumItem? album,
    Duration? duration,
    int? fee,
    String? localPath,
    MusicPlatform? platform,
    String? sourceId,
    String? mediaMid,
    String? hash,
    int? songType,
    int? mixSongId,
    int? fileId,
    bool? isCloudTrack,
  }) {
    return SongItem(
      id: id ?? this.id,
      name: name ?? this.name,
      artists: artists ?? this.artists,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      fee: fee ?? this.fee,
      localPath: localPath ?? this.localPath,
      platform: platform ?? this.platform,
      sourceId: sourceId ?? this.sourceId,
      mediaMid: mediaMid ?? this.mediaMid,
      hash: hash ?? this.hash,
      songType: songType ?? this.songType,
      mixSongId: mixSongId ?? this.mixSongId,
      fileId: fileId ?? this.fileId,
      isCloudTrack: isCloudTrack ?? this.isCloudTrack,
      nameNote: nameNote,
      qualityTag: qualityTag,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'platform': platform.code,
        if (sourceId != null) 'sourceId': sourceId,
        if (mediaMid != null) 'mediaMid': mediaMid,
        if (hash != null) 'hash': hash,
        if (songType != 0) 'songType': songType,
        if (mixSongId != 0) 'mixSongId': mixSongId,
        if (fileId != 0) 'fileId': fileId,
        if (isCloudTrack) 'isCloudTrack': true,
        if (nameNote != null) 'nameNote': nameNote,
        if (qualityTag != null) 'qualityTag': qualityTag,
        'ar': artists.map((a) => a.toJson()).toList(),
        'al': album.toJson(),
        'dt': duration.inMilliseconds,
        'fee': fee,
        if (localPath != null) 'localPath': localPath,
      };

  factory SongItem.fromJson(Map<String, dynamic> json) {
    final plat = MusicPlatform.fromCode(json['platform']?.toString());
    final rawArtists = (json['ar'] ?? json['artists']) as List<dynamic>? ?? const [];
    final rawAlbum = (json['al'] ?? json['album']) as Map<String, dynamic>? ?? const {};
    final dtMs = (json['dt'] ?? json['duration'] as num?)?.toInt() ?? 0;

    return SongItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '未知歌曲',
      artists: rawArtists
          .whereType<Map<String, dynamic>>()
          .map((a) => ArtistItem.fromJson({'platform': plat.code, ...a}))
          .toList(),
      album: AlbumItem.fromJson({'platform': plat.code, ...rawAlbum}),
      duration: Duration(milliseconds: dtMs),
      fee: (json['fee'] as num?)?.toInt() ?? 0,
      localPath: json['localPath']?.toString(),
      platform: plat,
      sourceId: json['sourceId']?.toString(),
      mediaMid: json['mediaMid']?.toString(),
      hash: json['hash']?.toString(),
      songType: (json['songType'] as num?)?.toInt() ?? 0,
      mixSongId: (json['mixSongId'] as num?)?.toInt() ?? 0,
      fileId: (json['fileId'] as num?)?.toInt() ?? 0,
      isCloudTrack: json['isCloudTrack'] == true,
      nameNote: json['nameNote']?.toString() ?? _readNameNote(json),
      qualityTag: json['qualityTag']?.toString() ?? _readQualityTag(json),
    );
  }

  static String? _readNameNote(Map<String, dynamic> json) {
    for (final key in const ['tns', 'transNames', 'alia', 'alias']) {
      final names = json[key];
      if (names is! List || names.isEmpty) continue;
      final name = names.first?.toString().trim() ?? '';
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  static String? _readQualityTag(Map<String, dynamic> json) {
    final privilege = json['privilege'];
    final best = privilege is Map ? privilege['maxBrLevel'] : null;
    if (best == 'jymaster') return '超清母带';
    if (best == 'hires' || json['hr'] is Map) return 'Hi-Res';
    if (best == 'lossless' || json['sq'] is Map) return '无损';
    return null;
  }
}

class PlaylistItem {
  final int id;
  final String name;
  final String coverImgUrl;
  final String description;
  final int trackCount;
  final int playCount;
  final String creatorName;
  final int creatorUserId;
  final int specialType;
  final bool isSubscribed;
  final MusicPlatform platform;
  final String? sourceId;
  final int dirId;
  final int listId;
  final bool isLikedPlaylist;
  final bool isChart;

  const PlaylistItem({
    required this.id,
    required this.name,
    required this.coverImgUrl,
    this.description = '',
    this.trackCount = 0,
    this.playCount = 0,
    this.creatorName = '',
    this.creatorUserId = 0,
    this.specialType = 0,
    this.isSubscribed = false,
    this.platform = MusicPlatform.netease,
    this.sourceId,
    this.dirId = 0,
    this.listId = 0,
    this.isLikedPlaylist = false,
    this.isChart = false,
  });

  MediaTarget toTarget() => MediaTarget(
        platform: platform,
        id: id,
        sourceId: sourceId,
        dirId: dirId,
        listId: listId,
        title: name,
        coverUrl: coverImgUrl,
        isChart: isChart,
        isLikedPlaylist: isLikedPlaylist,
      );

  PlaylistItem copyWith({bool? isSubscribed}) => PlaylistItem(
        id: id,
        name: name,
        coverImgUrl: coverImgUrl,
        description: description,
        trackCount: trackCount,
        playCount: playCount,
        creatorName: creatorName,
        creatorUserId: creatorUserId,
        specialType: specialType,
        isSubscribed: isSubscribed ?? this.isSubscribed,
        platform: platform,
        sourceId: sourceId,
        dirId: dirId,
        listId: listId,
        isLikedPlaylist: isLikedPlaylist,
        isChart: isChart,
      );

  factory PlaylistItem.fromJson(Map<String, dynamic> json) {
    final creator = json['creator'] as Map<String, dynamic>?;
    final rawCover = json['coverImgUrl'] ?? json['picUrl'] ?? '';
    return PlaylistItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '未命名歌单',
      coverImgUrl: rawCover.toString().replaceFirst('http://', 'https://'),
      description: json['description']?.toString() ?? '',
      trackCount: (json['trackCount'] as num?)?.toInt() ?? 0,
      playCount: (json['playCount'] as num?)?.toInt() ?? 0,
      creatorName: creator?['nickname']?.toString() ?? '',
      creatorUserId: (creator?['userId'] as num?)?.toInt() ?? 0,
      specialType: (json['specialType'] as num?)?.toInt() ?? 0,
      isSubscribed: json['subscribed'] == true,
      platform: MusicPlatform.fromCode(json['platform']?.toString()),
      sourceId: json['sourceId']?.toString(),
      dirId: (json['dirId'] as num?)?.toInt() ?? 0,
      listId: (json['listId'] as num?)?.toInt() ?? 0,
      isLikedPlaylist: json['isLikedPlaylist'] == true,
      isChart: json['isChart'] == true,
    );
  }
}

class LyricLine {
  final Duration timestamp;
  final Duration? endTimestamp;
  final String text;
  final String? translation;

  const LyricLine({
    required this.timestamp,
    this.endTimestamp,
    required this.text,
    this.translation,
  });

  static List<LyricLine> parseLrc(String lrc, {String? tlyric}) {
    final timeRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]');
    final offsetMatch = RegExp(
      r'^\s*\[offset:([+-]?\d+)\]\s*$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(lrc);
    // Standard LRC [offset:+ms] makes lyrics appear earlier (shift timestamps earlier).
    final offsetMs = int.tryParse(offsetMatch?.group(1) ?? '0') ?? 0;

    final transMap = <int, String>{};
    if (tlyric != null && tlyric.isNotEmpty) {
      for (final rawLine in tlyric.split('\n')) {
        final matches = timeRegex.allMatches(rawLine).toList();
        if (matches.isEmpty) continue;
        final content = rawLine.replaceAll(timeRegex, '').trim();
        if (content.isEmpty) continue;
        for (final m in matches) {
          final ms = (_parseMatchMs(m) - offsetMs).clamp(0, 86400000);
          transMap[ms] = content;
        }
      }
    }

    final events = <({int ms, String text})>[];
    for (final rawLine in lrc.split('\n')) {
      final matches = timeRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final content = rawLine.replaceAll(timeRegex, '').trim();
      for (final m in matches) {
        final ms = (_parseMatchMs(m) - offsetMs).clamp(0, 86400000);
        events.add((ms: ms, text: content));
      }
    }

    events.sort((a, b) => a.ms.compareTo(b.ms));

    final lines = <LyricLine>[];
    for (var i = 0; i < events.length; i++) {
      final ev = events[i];
      if (ev.text.isEmpty) continue;
      Duration? endTs;
      if (i + 1 < events.length &&
          events[i + 1].text.isEmpty &&
          events[i + 1].ms > ev.ms) {
        endTs = Duration(milliseconds: events[i + 1].ms);
      }
      lines.add(
        LyricLine(
          timestamp: Duration(milliseconds: ev.ms),
          endTimestamp: endTs,
          text: ev.text,
          translation: transMap[ev.ms],
        ),
      );
    }
    return lines;
  }

  static int _parseMatchMs(RegExpMatch m) {
    final min = int.tryParse(m.group(1) ?? '0') ?? 0;
    final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
    final fracStr = m.group(3) ?? '0';
    final frac = int.tryParse(fracStr.padRight(3, '0').substring(0, 3)) ?? 0;
    return (min * 60 + sec) * 1000 + frac;
  }
}

int _parseFlexibleInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

String _stripAudioExtension(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot <= 0) return fileName;
  final ext = fileName.substring(dot + 1).toLowerCase();
  const audioExts = {'mp3', 'flac', 'wav', 'aac', 'm4a', 'ogg', 'ape', 'wma', 'alac'};
  return audioExts.contains(ext) ? fileName.substring(0, dot) : fileName;
}

class CloudSongItem {
  final SongItem song;
  final MusicPlatform platform;
  final String fileName;
  final int fileSize;
  final int bitrate;
  final int addTimeMs;
  final int kvId;
  final bool isMatched;

  const CloudSongItem({
    required this.song,
    this.platform = MusicPlatform.netease,
    this.fileName = '',
    this.fileSize = 0,
    this.bitrate = 0,
    this.addTimeMs = 0,
    this.kvId = 0,
    this.isMatched = true,
  });

  int get kbps => bitrate > 10000 ? (bitrate / 1000).round() : bitrate;

  String get formattedFileSize => formatStorageBytes(fileSize);

  String get qualityBadge {
    final lowerName = fileName.toLowerCase();
    final quality = (kbps >= 700 ||
            lowerName.endsWith('.flac') ||
            lowerName.endsWith('.wav') ||
            lowerName.endsWith('.ape') ||
            lowerName.endsWith('.alac'))
        ? '无损'
        : (kbps >= 300 ? '320k' : (kbps > 0 ? '${kbps}k' : ''));
    final size = fileSize > 0 ? formattedFileSize : '';
    if (quality.isNotEmpty && size.isNotEmpty) return '$quality · $size';
    if (quality.isNotEmpty) return quality;
    return size;
  }

  factory CloudSongItem.fromJson(Map<String, dynamic> json) {
    final simple = json['simpleSong'] is Map<String, dynamic>
        ? json['simpleSong'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final outerId = _parseFlexibleInt(json['songId']);
    final simpleId = _parseFlexibleInt(simple['id']);
    final id = simpleId > 0 ? simpleId : outerId;

    final fileName = (json['fileName']?.toString() ?? '').trim();
    final simpleName = (simple['name']?.toString() ?? '').trim();
    final outerName = (json['songName']?.toString() ?? '').trim();
    final fallbackFileTitle = _stripAudioExtension(fileName).trim();
    final title = simpleName.isNotEmpty
        ? simpleName
        : (outerName.isNotEmpty
            ? outerName
            : (fallbackFileTitle.isNotEmpty ? fallbackFileTitle : '未知云盘歌曲'));

    final rawArtists =
        (simple['ar'] ?? simple['artists']) as List<dynamic>? ?? const [];
    final parsedArtists = rawArtists
        .whereType<Map<String, dynamic>>()
        .map(ArtistItem.fromJson)
        .where((a) => a.name.isNotEmpty)
        .toList();
    final outerArtist = (json['artist']?.toString() ?? '').trim();
    if (parsedArtists.isEmpty &&
        outerArtist.isNotEmpty &&
        outerArtist != '未知') {
      parsedArtists.add(ArtistItem(id: 0, name: outerArtist));
    }

    final rawAlbum =
        (simple['al'] ?? simple['album']) as Map<String, dynamic>? ??
            const <String, dynamic>{};
    final parsedAlbum = rawAlbum.isNotEmpty ? AlbumItem.fromJson(rawAlbum) : null;
    final outerAlbum = (json['album']?.toString() ?? '').trim();
    final rawCover = (parsedAlbum?.picUrl.isNotEmpty == true
            ? parsedAlbum!.picUrl
            : (json['coverUrl']?.toString() ?? ''))
        .trim()
        .replaceFirst('http://', 'https://');
    final albumName = (parsedAlbum != null &&
            parsedAlbum.name.isNotEmpty &&
            parsedAlbum.name != '未知专辑')
        ? parsedAlbum.name
        : (outerAlbum.isNotEmpty && outerAlbum != '未知' ? outerAlbum : '云盘音乐');

    final album = AlbumItem(
      id: parsedAlbum?.id ?? 0,
      name: albumName,
      picUrl: rawCover,
      artistName: parsedArtists.map((a) => a.name).join(' / '),
      artists: parsedArtists,
      trackCount: parsedAlbum?.trackCount ?? 0,
      publishTimeMs: parsedAlbum?.publishTimeMs ?? 0,
      description: parsedAlbum?.description ?? '',
      company: parsedAlbum?.company ?? '',
    );

    final durationMs = _parseFlexibleInt(
      simple['dt'] ?? simple['duration'] ?? json['duration'],
    );

    return CloudSongItem(
      song: SongItem(
        id: id,
        name: title,
        artists: parsedArtists,
        album: album,
        duration: Duration(milliseconds: durationMs),
        fee: 0,
        isCloudTrack: true,
      ),
      platform: MusicPlatform.netease,
      fileName: fileName,
      fileSize: _parseFlexibleInt(json['fileSize']),
      bitrate: _parseFlexibleInt(json['bitrate']),
      addTimeMs: _parseFlexibleInt(json['addTime']),
      isMatched: simpleId > 0 && rawArtists.isNotEmpty,
    );
  }

  factory CloudSongItem.fromKugouJson(Map<String, dynamic> json) {
    final hash =
        (json['hash'] ?? json['filehash'] ?? json['FileHash'] ?? '').toString().trim();
    final rawFileName =
        (json['name'] ?? json['filename'] ?? json['file_name'] ?? '').toString().trim();
    final baseName = _stripAudioExtension(rawFileName).trim();

    var title = (json['songname'] ?? json['audio_name'] ?? '').toString().trim();
    var artistText =
        (json['author_name'] ?? json['singername'] ?? json['artist'] ?? '').toString().trim();

    if (title.isEmpty && baseName.isNotEmpty) {
      if (baseName.contains(' - ')) {
        final idx = baseName.indexOf(' - ');
        if (artistText.isEmpty) {
          artistText = baseName.substring(0, idx).trim();
        }
        title = baseName.substring(idx + 3).trim();
      } else {
        title = baseName;
      }
    }
    if (title.isEmpty) title = '未知云盘歌曲';

    final artists = <ArtistItem>[];
    final authorId = _parseFlexibleInt(json['author_id']);
    if (artistText.isNotEmpty && artistText != '未知') {
      for (final part in artistText.split(RegExp(r'[/、,]'))) {
        final trimmed = part.trim();
        if (trimmed.isNotEmpty) {
          artists.add(
            ArtistItem(
              id: artists.isEmpty ? authorId : 0,
              sourceId: artists.isEmpty && authorId > 0 ? '$authorId' : null,
              name: trimmed,
              platform: MusicPlatform.kugou,
            ),
          );
        }
      }
    }

    final albumId = _parseFlexibleInt(json['album_id']);
    final albumName = (json['album_name'] ?? '').toString().trim();
    final rawCover = (json['img'] ??
            json['sizable_cover'] ??
            json['cover'] ??
            json['album_img'] ??
            '')
        .toString()
        .trim()
        .replaceAll('{size}', '400')
        .replaceFirst('http://', 'https://');

    final kvId = _parseFlexibleInt(json['kv_id'] ?? json['fileid'] ?? json['id']);
    final albumAudioId =
        _parseFlexibleInt(json['album_audio_id'] ?? json['mixsongid']);
    final audioId = _parseFlexibleInt(json['audio_id'] ?? json['audioid']);
    final numericId = audioId > 0
        ? audioId
        : (albumAudioId > 0
            ? albumAudioId
            : (kvId > 0 ? kvId : (hash.isNotEmpty ? hash.hashCode.abs() : 0)));

    final rawDur = _parseFlexibleInt(json['timelen'] ?? json['duration']);
    final durMs = rawDur > 10000 ? rawDur : rawDur * 1000;
    final rawAdd = _parseFlexibleInt(json['add_time'] ?? json['upload_time']);
    final addMs = rawAdd > 0 && rawAdd < 1000000000000 ? rawAdd * 1000 : rawAdd;

    return CloudSongItem(
      song: SongItem(
        id: numericId,
        name: title,
        artists: artists,
        album: AlbumItem(
          id: albumId,
          sourceId: albumId > 0 ? '$albumId' : null,
          name: albumName.isNotEmpty ? albumName : '酷狗云盘',
          picUrl: rawCover,
          artistName: artists.map((a) => a.name).join(' / '),
          artists: artists,
          platform: MusicPlatform.kugou,
        ),
        duration: Duration(milliseconds: durMs),
        fee: 0,
        platform: MusicPlatform.kugou,
        sourceId: hash.isNotEmpty ? hash : '$kvId',
        hash: hash,
        mixSongId: albumAudioId,
        fileId: kvId,
        isCloudTrack: true,
      ),
      platform: MusicPlatform.kugou,
      fileName: rawFileName.isNotEmpty ? rawFileName : title,
      fileSize: _parseFlexibleInt(json['filesize'] ?? json['size']),
      bitrate: _parseFlexibleInt(json['bitrate'] ?? json['bitRate']),
      addTimeMs: addMs,
      kvId: kvId,
      isMatched: albumAudioId > 0 || audioId > 0,
    );
  }
}

class CloudDriveData {
  final MusicPlatform platform;
  final int count;
  final int usedSizeBytes;
  final int maxSizeBytes;
  final List<CloudSongItem> items;

  const CloudDriveData({
    this.platform = MusicPlatform.netease,
    this.count = 0,
    this.usedSizeBytes = 0,
    this.maxSizeBytes = 0,
    this.items = const [],
  });

  String get formattedUsedSize => formatStorageBytes(usedSizeBytes);
  String get formattedMaxSize => formatStorageBytes(maxSizeBytes);

  double get usageRatio {
    if (maxSizeBytes <= 0 || usedSizeBytes <= 0) return 0;
    return (usedSizeBytes / maxSizeBytes).clamp(0.0, 1.0);
  }
}

class HotSearchItem {
  final String keyword;
  final String description;
  final int score;
  final String coverUrl;
  final String badgeLabel;
  final MusicPlatform platform;

  const HotSearchItem({
    required this.keyword,
    this.description = '',
    this.score = 0,
    this.coverUrl = '',
    this.badgeLabel = '',
    required this.platform,
  });
}

String formatStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var idx = 0;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  final decimals = idx <= 1 ? 0 : (idx >= 3 ? 2 : 1);
  return '${value.toStringAsFixed(decimals)} ${units[idx]}';
}

enum AudioOutputKind {
  auto,
  speaker,
  headphone,
  bluetooth,
  other;

  static AudioOutputKind fromId(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'speaker' => AudioOutputKind.speaker,
      'headphone' => AudioOutputKind.headphone,
      'bluetooth' => AudioOutputKind.bluetooth,
      'other' => AudioOutputKind.other,
      _ => AudioOutputKind.auto,
    };
  }

  String get shortLabel => switch (this) {
        AudioOutputKind.auto => '自动',
        AudioOutputKind.speaker => '外放',
        AudioOutputKind.headphone => '耳机',
        AudioOutputKind.bluetooth => '蓝牙',
        AudioOutputKind.other => '设备',
      };
}

class AudioOutputDevice {
  final String id;
  final String name;
  final AudioOutputKind kind;
  final bool isConnected;
  final bool isActive;

  const AudioOutputDevice({
    required this.id,
    required this.name,
    required this.kind,
    this.isConnected = true,
    this.isActive = false,
  });

  AudioOutputDevice copyWith({
    String? id,
    String? name,
    AudioOutputKind? kind,
    bool? isConnected,
    bool? isActive,
  }) {
    return AudioOutputDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      isConnected: isConnected ?? this.isConnected,
      isActive: isActive ?? this.isActive,
    );
  }
}
