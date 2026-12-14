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

  const SongUrlInfo({
    required this.url,
    required this.type,
    required this.bitrate,
    required this.sampleRate,
    required this.level,
  });

  String get badgeLabel {
    if (level == 'hires' || level == 'jymaster' || level == 'sky') {
      final khz = sampleRate > 0 ? ' ${(sampleRate / 1000).toStringAsFixed(0)}kHz' : '';
      return 'Hi-Res$khz';
    }
    if (level == 'lossless' || type.toLowerCase() == 'flac') {
      return '无损 FLAC';
    }
    if (level == 'exhigh' || bitrate >= 300000) {
      return '极高 320k';
    }
    return '标准';
  }
}

class UserProfile {
  final int userId;
  final String nickname;
  final String avatarUrl;
  final String signature;
  final int vipType;

  const UserProfile({
    required this.userId,
    required this.nickname,
    required this.avatarUrl,
    this.signature = '',
    this.vipType = 0,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      nickname: json['nickname']?.toString() ?? '网易云用户',
      avatarUrl: (json['avatarUrl']?.toString() ?? '').replaceFirst('http://', 'https://'),
      signature: json['signature']?.toString() ?? '',
      vipType: (json['vipType'] as num?)?.toInt() ?? 0,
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

  const ArtistItem({
    required this.id,
    required this.name,
    this.picUrl,
    this.briefDesc = '',
    this.alias = const [],
    this.musicSize = 0,
    this.albumSize = 0,
  });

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
  });

  String get publishYear {
    if (publishTimeMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(publishTimeMs);
    return dt.year > 1900 ? '${dt.year}' : '';
  }

  factory AlbumItem.fromJson(Map<String, dynamic> json) {
    final rawArtists = json['artists'] as List<dynamic>? ?? const [];
    final parsedArtists = rawArtists
        .whereType<Map<String, dynamic>>()
        .map(ArtistItem.fromJson)
        .where((a) => a.name.isNotEmpty)
        .toList();
    final rawSingleArtist = json['artist'];
    if (parsedArtists.isEmpty && rawSingleArtist is Map<String, dynamic>) {
      final single = ArtistItem.fromJson(rawSingleArtist);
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

  const SongItem({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.duration,
    this.fee = 0,
    this.localPath,
  });

  bool get isLocal => localPath != null && localPath!.isNotEmpty;

  String get artistNames =>
      artists.isEmpty ? '未知歌手' : artists.map((a) => a.name).join(' / ');

  String get coverUrl => album.picUrl;

  bool get isVipOnly => fee == 1;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ar': artists
            .map((a) => {'id': a.id, 'name': a.name, 'picUrl': a.picUrl})
            .toList(),
        'al': {
          'id': album.id,
          'name': album.name,
          'picUrl': album.picUrl,
        },
        'dt': duration.inMilliseconds,
        'fee': fee,
        if (localPath != null) 'localPath': localPath,
      };

  factory SongItem.fromJson(Map<String, dynamic> json) {
    final rawArtists = (json['ar'] ?? json['artists']) as List<dynamic>? ?? const [];
    final rawAlbum = (json['al'] ?? json['album']) as Map<String, dynamic>? ?? const {};
    final dtMs = (json['dt'] ?? json['duration'] as num?)?.toInt() ?? 0;

    return SongItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '未知歌曲',
      artists: rawArtists
          .whereType<Map<String, dynamic>>()
          .map(ArtistItem.fromJson)
          .toList(),
      album: AlbumItem.fromJson(rawAlbum),
      duration: Duration(milliseconds: dtMs),
      fee: (json['fee'] as num?)?.toInt() ?? 0,
      localPath: json['localPath']?.toString(),
    );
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
  });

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
    );
  }
}

class LyricLine {
  final Duration timestamp;
  final String text;
  final String? translation;

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.translation,
  });

  static List<LyricLine> parseLrc(String lrc, {String? tlyric}) {
    final timeRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]');
    final transMap = <int, String>{};

    if (tlyric != null && tlyric.isNotEmpty) {
      for (final rawLine in tlyric.split('\n')) {
        final matches = timeRegex.allMatches(rawLine).toList();
        if (matches.isEmpty) continue;
        final content = rawLine.replaceAll(timeRegex, '').trim();
        if (content.isEmpty) continue;
        for (final m in matches) {
          final ms = _parseMatchMs(m);
          transMap[ms] = content;
        }
      }
    }

    final lines = <LyricLine>[];
    for (final rawLine in lrc.split('\n')) {
      final matches = timeRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final content = rawLine.replaceAll(timeRegex, '').trim();
      if (content.isEmpty) continue;
      for (final m in matches) {
        final ms = _parseMatchMs(m);
        lines.add(
          LyricLine(
            timestamp: Duration(milliseconds: ms),
            text: content,
            translation: transMap[ms],
          ),
        );
      }
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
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
  final String fileName;
  final int fileSize;
  final int bitrate;
  final int addTimeMs;
  final bool isMatched;

  const CloudSongItem({
    required this.song,
    this.fileName = '',
    this.fileSize = 0,
    this.bitrate = 0,
    this.addTimeMs = 0,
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
      ),
      fileName: fileName,
      fileSize: _parseFlexibleInt(json['fileSize']),
      bitrate: _parseFlexibleInt(json['bitrate']),
      addTimeMs: _parseFlexibleInt(json['addTime']),
      isMatched: simpleId > 0 && rawArtists.isNotEmpty,
    );
  }
}

class CloudDriveData {
  final int count;
  final int usedSizeBytes;
  final int maxSizeBytes;
  final List<CloudSongItem> items;

  const CloudDriveData({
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
