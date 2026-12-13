import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../models/music_models.dart';

class LocalAudioTags {
  final String? title;
  final String? artist;
  final String? album;
  final Duration duration;

  const LocalAudioTags({
    this.title,
    this.artist,
    this.album,
    this.duration = Duration.zero,
  });
}

class LocalTagParser {
  LocalTagParser._();

  static const Set<String> supportedExtensions = {
    'mp3',
    'flac',
    'wav',
    'm4a',
    'aac',
    'ogg',
    'opus',
    'wma',
    'ape',
    'alac',
  };

  static bool isSupportedAudioFile(String path) {
    final dot = path.lastIndexOf('.');
    if (dot == -1 || dot == path.length - 1) return false;
    return supportedExtensions.contains(path.substring(dot + 1).toLowerCase());
  }

  static int stableLocalSongId(String filePath) {
    // FNV-1a 31-bit negative ID so it never collides with positive NetEase IDs.
    var hash = 0x811c9dc5;
    final units = filePath.toLowerCase().codeUnits;
    for (final u in units) {
      hash ^= u;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return -(hash == 0 ? 1 : hash);
  }

  static Future<SongItem> buildSongFromFile(File file) async {
    final tags = await parseFile(file);
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : file.path.split(RegExp(r'[\\/]')).last;
    final dot = fileName.lastIndexOf('.');
    final baseName = dot > 0 ? fileName.substring(0, dot) : fileName;

    var fallbackTitle = baseName.trim();
    var fallbackArtist = '本地音频';
    final dashIdx = baseName.indexOf(' - ');
    if (dashIdx > 0 && dashIdx + 3 < baseName.length) {
      final left = baseName.substring(0, dashIdx).trim();
      final right = baseName.substring(dashIdx + 3).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        fallbackArtist = left;
        fallbackTitle = right;
      }
    }

    final title = (tags.title != null && tags.title!.trim().isNotEmpty)
        ? tags.title!.trim()
        : (fallbackTitle.isNotEmpty ? fallbackTitle : '未知音频');
    final artist = (tags.artist != null && tags.artist!.trim().isNotEmpty)
        ? tags.artist!.trim()
        : fallbackArtist;
    final album = (tags.album != null && tags.album!.trim().isNotEmpty)
        ? tags.album!.trim()
        : '本地音乐';

    return SongItem(
      id: stableLocalSongId(file.path),
      name: title,
      artists: [ArtistItem(id: 0, name: artist)],
      album: AlbumItem(id: 0, name: album, picUrl: ''),
      duration: tags.duration,
      localPath: file.path,
    );
  }

  static Future<LocalAudioTags> parseFile(File file) async {
    try {
      final pathLower = file.path.toLowerCase();
      final raf = await file.open();
      try {
        final fileLen = await raf.length();
        final readLen = fileLen < 262144 ? fileLen : 262144;
        final bytes = await raf.read(readLen);
        if (bytes.length < 12) return const LocalAudioTags();

        if (pathLower.endsWith('.flac') ||
            (bytes[0] == 0x66 &&
                bytes[1] == 0x4C &&
                bytes[2] == 0x61 &&
                bytes[3] == 0x43)) {
          return _parseFlac(bytes);
        }
        if (pathLower.endsWith('.wav') &&
            bytes[0] == 0x52 &&
            bytes[1] == 0x49 &&
            bytes[2] == 0x46 &&
            bytes[3] == 0x46) {
          return _parseWav(bytes, fileLen);
        }
        if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
          return _parseId3v2(bytes);
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return const LocalAudioTags();
  }

  static LocalAudioTags _parseFlac(Uint8List bytes) {
    if (bytes.length < 42) return const LocalAudioTags();
    if (bytes[0] != 0x66 ||
        bytes[1] != 0x4C ||
        bytes[2] != 0x61 ||
        bytes[3] != 0x43) {
      return const LocalAudioTags();
    }

    var offset = 4;
    var duration = Duration.zero;
    String? title;
    String? artist;
    String? album;

    while (offset + 4 <= bytes.length) {
      final header = bytes[offset];
      final isLast = (header & 0x80) != 0;
      final blockType = header & 0x7F;
      final blockLen =
          (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];
      offset += 4;
      if (offset + blockLen > bytes.length) break;

      if (blockType == 0 && blockLen >= 18) {
        // STREAMINFO
        final b10 = bytes[offset + 10];
        final b11 = bytes[offset + 11];
        final b12 = bytes[offset + 12];
        final b13 = bytes[offset + 13];
        final b14 = bytes[offset + 14];
        final b15 = bytes[offset + 15];
        final b16 = bytes[offset + 16];
        final b17 = bytes[offset + 17];
        final sampleRate = (b10 << 12) | (b11 << 4) | (b12 >> 4);
        final totalSamples = ((b13 & 0x0F) << 32) |
            (b14 << 24) |
            (b15 << 16) |
            (b16 << 8) |
            b17;
        if (sampleRate > 0 && totalSamples > 0) {
          duration = Duration(
            milliseconds: ((totalSamples * 1000) / sampleRate).round(),
          );
        }
      } else if (blockType == 4 && blockLen >= 8) {
        // VORBIS_COMMENT (little-endian lengths)
        var pos = offset;
        final vendorLen = _le32(bytes, pos);
        pos += 4 + vendorLen;
        if (pos + 4 <= offset + blockLen) {
          final count = _le32(bytes, pos);
          pos += 4;
          for (var i = 0; i < count && pos + 4 <= offset + blockLen; i++) {
            final itemLen = _le32(bytes, pos);
            pos += 4;
            if (itemLen < 0 || pos + itemLen > offset + blockLen) break;
            final entry = utf8.decode(
              bytes.sublist(pos, pos + itemLen),
              allowMalformed: true,
            );
            pos += itemLen;
            final eq = entry.indexOf('=');
            if (eq > 0) {
              final key = entry.substring(0, eq).toUpperCase();
              final val = entry.substring(eq + 1).trim();
              if (val.isEmpty) continue;
              if (key == 'TITLE') title ??= val;
              if (key == 'ARTIST') artist ??= val;
              if (key == 'ALBUM') album ??= val;
            }
          }
        }
      }

      offset += blockLen;
      if (isLast) break;
    }

    return LocalAudioTags(
      title: title,
      artist: artist,
      album: album,
      duration: duration,
    );
  }

  static LocalAudioTags _parseWav(Uint8List bytes, int fileLen) {
    if (bytes.length < 36) return const LocalAudioTags();
    final byteRate = _le32(bytes, 28);
    if (byteRate <= 0 || fileLen <= 44) return const LocalAudioTags();
    final seconds = (fileLen - 44) / byteRate;
    return LocalAudioTags(
      duration: Duration(milliseconds: (seconds * 1000).round()),
    );
  }

  static LocalAudioTags _parseId3v2(Uint8List bytes) {
    if (bytes.length < 10) return const LocalAudioTags();
    final majorVer = bytes[3];
    final tagSize = ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);
    final limit = (10 + tagSize).clamp(10, bytes.length);

    String? title;
    String? artist;
    String? album;
    var offset = 10;

    while (offset + 10 <= limit) {
      if (bytes[offset] == 0) break;
      final frameId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final frameSize = majorVer >= 4
          ? (((bytes[offset + 4] & 0x7F) << 21) |
              ((bytes[offset + 5] & 0x7F) << 14) |
              ((bytes[offset + 6] & 0x7F) << 7) |
              (bytes[offset + 7] & 0x7F))
          : ((bytes[offset + 4] << 24) |
              (bytes[offset + 5] << 16) |
              (bytes[offset + 6] << 8) |
              bytes[offset + 7]);
      offset += 10;
      if (frameSize <= 1 || offset + frameSize > limit) break;

      if (frameId == 'TIT2' || frameId == 'TPE1' || frameId == 'TALB') {
        final decoded = _decodeId3Text(bytes.sublist(offset, offset + frameSize));
        if (decoded.isNotEmpty) {
          if (frameId == 'TIT2') title ??= decoded;
          if (frameId == 'TPE1') artist ??= decoded;
          if (frameId == 'TALB') album ??= decoded;
        }
      }
      offset += frameSize;
    }

    return LocalAudioTags(title: title, artist: artist, album: album);
  }

  static String _decodeId3Text(List<int> raw) {
    if (raw.isEmpty) return '';
    final encoding = raw[0];
    final payload = raw.sublist(1);
    while (payload.isNotEmpty && payload.last == 0) {
      payload.removeLast();
    }
    if (payload.isEmpty) return '';

    if (encoding == 3) {
      // UTF-8
      return utf8.decode(payload, allowMalformed: true).trim();
    }
    if (encoding == 1 || encoding == 2) {
      // UTF-16 (with or without BOM)
      var start = 0;
      var littleEndian = encoding == 1;
      if (payload.length >= 2) {
        if (payload[0] == 0xFF && payload[1] == 0xFE) {
          littleEndian = true;
          start = 2;
        } else if (payload[0] == 0xFE && payload[1] == 0xFF) {
          littleEndian = false;
          start = 2;
        }
      }
      final units = <int>[];
      for (var i = start; i + 1 < payload.length; i += 2) {
        final unit = littleEndian
            ? (payload[i] | (payload[i + 1] << 8))
            : ((payload[i] << 8) | payload[i + 1]);
        if (unit == 0) break;
        units.add(unit);
      }
      return String.fromCharCodes(units).trim();
    }
    // ISO-8859-1 or fallback UTF-8
    return utf8.decode(payload, allowMalformed: true).trim();
  }

  static int _le32(Uint8List b, int offset) {
    return b[offset] |
        (b[offset + 1] << 8) |
        (b[offset + 2] << 16) |
        (b[offset + 3] << 24);
  }
}
