import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/apple_music_theme.dart';

/// [ImageProvider] for NetEase CDN artwork that replaces the default `dart:io`
/// `User-Agent` header cleanly using `HttpHeaders.set` instead of
/// `NetworkImage`'s `.add`, avoiding `Dart/3.x` prefixes rejected with HTTP
/// 403 by NetEase playlist cover CDN hosts.
@immutable
class NeteaseNetworkImage extends ImageProvider<NeteaseNetworkImage> {
  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
    'Referer': 'https://music.163.com/',
  };

  static HttpClient? _sharedHttpClient;
  static HttpOverrides? _sharedOverrides;

  static HttpClient _resolveHttpClient() {
    final current = HttpOverrides.current;
    if (_sharedHttpClient != null && identical(_sharedOverrides, current)) {
      return _sharedHttpClient!;
    }
    _sharedOverrides = current;
    final client = HttpClient()
      ..autoUncompress = false
      ..userAgent = null;
    _sharedHttpClient = client;
    return client;
  }

  static Map<String, String> headersForUrl(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    final ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';
    if (host.contains('qq.com') || host.contains('gtimg.cn')) {
      return {'User-Agent': ua, 'Referer': 'https://y.qq.com/'};
    }
    if (host.contains('kugou.com') || host.contains('kgimg.com')) {
      return {'User-Agent': ua};
    }
    return {'User-Agent': ua, 'Referer': 'https://music.163.com/'};
  }

  /// Resolves clean image URL and optional fallback URL across NetEase/QQ/Kugou.
  static ({String primary, String? fallback}) resolveArtworkUrl(
    String rawUrl, {
    int targetPx = 300,
  }) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return (primary: '', fallback: null);
    final uri = Uri.tryParse(trimmed);
    final host = uri?.host.toLowerCase() ?? '';

    if (host.contains('kugou.com') || host.contains('kgimg.com')) {
      final sized = trimmed.replaceAll('{size}', '$targetPx');
      if (sized.startsWith('http://') || sized.startsWith('https://')) {
        return (primary: sized, fallback: null);
      }
      return (primary: '', fallback: null);
    }

    final httpsUrl = trimmed.replaceFirst('http://', 'https://');
    if (!httpsUrl.startsWith('https://')) return (primary: '', fallback: null);

    if (host.contains('126.net') &&
        !httpsUrl.contains('param=') &&
        !httpsUrl.contains('imageView=')) {
      final sep = httpsUrl.contains('?') ? '&' : '?';
      return (
        primary: '$httpsUrl${sep}param=${targetPx}y$targetPx',
        fallback: httpsUrl,
      );
    }

    return (primary: httpsUrl, fallback: null);
  }

  /// Downloads image bytes using clean `HttpHeaders.set` headers, falling back
  /// once to [fallbackUrl] if [url] fails with a non-200 status.
  static Future<Uint8List> fetchImageBytes(
    String url, {
    String? fallbackUrl,
    Map<String, String>? headers,
    void Function(int cumulative, int? total)? onProgress,
  }) async {
    final client = _resolveHttpClient();
    final effectiveHeaders = headers ?? headersForUrl(url);

    Future<(int statusCode, Uint8List bytes, Uri uri)> attempt(
      String rawUrl,
    ) async {
      final resolved = Uri.base.resolve(rawUrl);
      final request = await client.getUrl(resolved);
      effectiveHeaders.forEach((name, value) {
        request.headers.set(name, value);
      });
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<List<int>>(<int>[]);
        return (response.statusCode, Uint8List(0), resolved);
      }
      final bytes = await consolidateHttpClientResponseBytes(
        response,
        onBytesReceived: onProgress,
      );
      return (response.statusCode, bytes, resolved);
    }

    var result = await attempt(url);
    if (result.$1 != HttpStatus.ok &&
        fallbackUrl != null &&
        fallbackUrl.isNotEmpty &&
        fallbackUrl != url) {
      result = await attempt(fallbackUrl);
    }

    if (result.$1 != HttpStatus.ok) {
      throw NetworkImageLoadException(
        statusCode: result.$1,
        uri: result.$3,
      );
    }
    if (result.$2.isEmpty) {
      throw Exception('NeteaseNetworkImage returned empty bytes: ${result.$3}');
    }
    return result.$2;
  }

  final String url;
  final String? fallbackUrl;
  final double scale;
  final Map<String, String> headers;

  const NeteaseNetworkImage(
    this.url, {
    this.fallbackUrl,
    this.scale = 1.0,
    Map<String, String>? headers,
  }) : headers = headers ?? const {};

  @override
  Future<NeteaseNetworkImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<NeteaseNetworkImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    NeteaseNetworkImage key,
    ImageDecoderCallback decode,
  ) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, chunkEvents, decode: decode),
      chunkEvents: chunkEvents.stream,
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<NeteaseNetworkImage>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    NeteaseNetworkImage key,
    StreamController<ImageChunkEvent> chunkEvents, {
    required ImageDecoderCallback decode,
  }) async {
    try {
      assert(key == this);
      final bytes = await fetchImageBytes(
        key.url,
        fallbackUrl: key.fallbackUrl,
        headers: key.headers.isEmpty ? null : key.headers,
        onProgress: (cumulative, total) {
          chunkEvents.add(
            ImageChunkEvent(
              cumulativeBytesLoaded: cumulative,
              expectedTotalBytes: total,
            ),
          );
        },
      );
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      rethrow;
    } finally {
      unawaited(
        chunkEvents.close().catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'painting library',
              context: ErrorDescription(
                'while closing chunkEvents stream in NeteaseNetworkImage',
              ),
            ),
          );
        }),
      );
    }
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is NeteaseNetworkImage &&
        other.url == url &&
        other.fallbackUrl == fallbackUrl &&
        other.scale == scale &&
        mapEquals(other.headers, headers);
  }

  @override
  int get hashCode => Object.hash(
        url,
        fallbackUrl,
        scale,
        Object.hashAll(
          headers.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() =>
      '${objectRuntimeType(this, 'NeteaseNetworkImage')}("$url", scale: ${scale.toStringAsFixed(1)})';
}

class AlbumArt extends StatelessWidget {
  final String url;
  final double size;
  final double borderRadius;
  final bool withShadow;

  const AlbumArt({
    super.key,
    required this.url,
    required this.size,
    this.borderRadius = 8,
    this.withShadow = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final px = (size * 2).toInt().clamp(80, 800);
    final resolved = NeteaseNetworkImage.resolveArtworkUrl(url, targetPx: px);

    final child = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: resolved.primary.isEmpty
          ? _placeholder(p)
          : Image(
              image: NeteaseNetworkImage(
                resolved.primary,
                fallbackUrl: resolved.fallback,
              ),
              width: size,
              height: size,
              fit: BoxFit.cover,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) {
                  return child;
                }
                return _placeholder(p);
              },
              errorBuilder: (_, _, _) => _placeholder(p),
            ),
    );

    if (!withShadow) return child;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.45 : 0.16),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _placeholder(ThemePalette p) {
    return Container(
      width: size,
      height: size,
      color: p.surfaceElevated,
      alignment: Alignment.center,
      child: Icon(
        CupertinoIcons.music_note_2,
        size: size * 0.42,
        color: p.textTertiary,
      ),
    );
  }
}
