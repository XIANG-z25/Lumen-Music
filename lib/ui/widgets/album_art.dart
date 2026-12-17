import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/system/artwork_disk_cache.dart';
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

  /// Some CDN nodes accept a connection and then never answer. Without a limit
  /// such a cover never appears, and a few of them use up every connection
  /// [HttpClient.maxConnectionsPerHost] allows, blocking the healthy ones too.
  @visibleForTesting
  static Duration connectTimeout = const Duration(seconds: 6);
  @visibleForTesting
  static Duration responseTimeout = const Duration(seconds: 8);

  /// Servers that recently stalled, and when to try them again.
  ///
  /// Kept per address and not per host: NetEase's p1 to p4 all resolve to the
  /// same servers, and the system keeps picking the same one of them.
  static final Map<String, DateTime> _stalledServers = {};
  static const Duration _stalledServerPause = Duration(minutes: 5);

  @visibleForTesting
  static Future<List<InternetAddress>> Function(String host) lookupHost =
      InternetAddress.lookup;

  @visibleForTesting
  static void resetNetworkState() {
    _sharedHttpClient?.close(force: true);
    _sharedHttpClient = null;
    _stalledServers.clear();
  }

  static void _markStalled(InternetAddress? server) {
    if (server == null) return;
    _stalledServers[server.address] = DateTime.now().add(_stalledServerPause);
  }

  static bool _isStalled(InternetAddress server) {
    final until = _stalledServers[server.address];
    return until != null && DateTime.now().isBefore(until);
  }

  /// Connects like [HttpClient] does by default, but passes over servers that
  /// recently stalled as long as the host has others.
  static Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
    Object target = uri.host;
    if (_stalledServers.isNotEmpty) {
      final servers = await lookupHost(uri.host);
      final healthy = servers.where((s) => !_isStalled(s)).toList();
      if (healthy.isNotEmpty && healthy.length < servers.length) {
        target = healthy.first;
      }
    }
    final tcp = await Socket.startConnect(target, uri.port);
    if (!uri.isScheme('https')) return tcp;

    Socket? plain;
    Future<Socket> handshake() async {
      final socket = plain = await tcp.socket;
      final server = socket.remoteAddress;
      try {
        return await SecureSocket.secure(socket, host: uri.host)
            .timeout(connectTimeout);
      } on TimeoutException {
        _markStalled(server);
        socket.destroy();
        throw SocketException('TLS handshake timed out', address: server);
      }
    }

    return ConnectionTask.fromSocket(handshake(), () {
      tcp.cancel();
      plain?.destroy();
    });
  }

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
      ..userAgent = null
      // A fast fling can request dozens of covers at once; unbounded parallel
      // TLS handshakes compete with the UI isolate for CPU.
      ..maxConnectionsPerHost = 6
      // Connecting and the TLS handshake, which is limited in [_connect].
      ..connectionTimeout = connectTimeout * 2
      ..connectionFactory = _connect
      ..idleTimeout = const Duration(seconds: 20);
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
      final sized =
          trimmed.replaceAll('{size}', '${_snapUp(targetPx, _kugouSizes)}');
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

    // QQ covers carry their size in the path; list rows otherwise download and
    // decode the same 300-800 px file as the full-screen player.
    if (host.contains('gtimg.cn')) {
      final match = _qqSizePattern.firstMatch(httpsUrl);
      if (match != null) {
        final size = _snapUp(targetPx, _qqSizes);
        final sized = httpsUrl.replaceRange(
          match.start,
          match.end,
          'R${size}x${size}M',
        );
        return (
          primary: sized,
          fallback: sized == httpsUrl ? null : httpsUrl,
        );
      }
    }

    return (primary: httpsUrl, fallback: null);
  }

  static const List<int> _kugouSizes = [120, 240, 400, 480, 800];
  static const List<int> _qqSizes = [150, 300, 500, 800];
  static final RegExp _qqSizePattern = RegExp(r'R\d+x\d+M');

  static int _snapUp(int value, List<int> sizes) =>
      sizes.firstWhere((s) => s >= value, orElse: () => sizes.last);

  /// Pixel sizes artwork is requested and decoded at.
  ///
  /// Snapping to a few buckets lets a cover shown at 42 and 48 logical pixels
  /// share one download, one cache entry and one GPU texture.
  static const List<int> _pixelBuckets = [120, 180, 300, 480, 800];

  static int bucketPx(double logicalSize, double devicePixelRatio) {
    // Beyond 3x the extra texels are invisible on a cover but cost memory.
    final dpr = devicePixelRatio.clamp(1.0, 3.0);
    // Tolerate up to 8% upscaling before jumping to the next bucket.
    return _snapUp((logicalSize * dpr / 1.08).round(), _pixelBuckets);
  }

  static const int _maxAttempts = 3;

  /// Downloads image bytes using clean `HttpHeaders.set` headers. A server that
  /// does not answer is replaced by another one; a non-200 status falls back
  /// once to [fallbackUrl].
  static Future<Uint8List> fetchImageBytes(
    String url, {
    String? fallbackUrl,
    Map<String, String>? headers,
  }) async {
    final client = _resolveHttpClient();
    final effectiveHeaders = headers ?? headersForUrl(url);

    Future<(int statusCode, Uint8List bytes, Uri uri)> attempt(Uri uri) async {
      final request = await client.getUrl(uri);
      try {
        effectiveHeaders.forEach(request.headers.set);
        final response = await request.close().timeout(responseTimeout);
        // Restarts with every chunk: a slow download is fine, a dead one is not.
        final body = response.timeout(responseTimeout);
        if (response.statusCode != HttpStatus.ok) {
          await body.drain<void>();
          return (response.statusCode, Uint8List(0), uri);
        }
        final builder = BytesBuilder(copy: false);
        await body.forEach(builder.add);
        return (response.statusCode, builder.takeBytes(), uri);
      } on TimeoutException {
        _markStalled(request.connectionInfo?.remoteAddress);
        request.abort();
        rethrow;
      }
    }

    Future<(int statusCode, Uint8List bytes, Uri uri)> attemptAny(
      String rawUrl,
    ) async {
      final uri = Uri.base.resolve(rawUrl);
      for (var left = _maxAttempts - 1; ; left--) {
        try {
          return await attempt(uri);
        } on IOException {
          if (left == 0) rethrow;
        } on TimeoutException {
          if (left == 0) rethrow;
        }
      }
    }

    var result = await attemptAny(url);
    if (result.$1 != HttpStatus.ok &&
        fallbackUrl != null &&
        fallbackUrl.isNotEmpty &&
        fallbackUrl != url) {
      result = await attemptAny(fallbackUrl);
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

  /// Upper bound, in pixels, for the shorter side of the decoded bitmap.
  /// `null` decodes at the file's native resolution.
  final int? decodePx;
  final Map<String, String> headers;

  const NeteaseNetworkImage(
    this.url, {
    this.fallbackUrl,
    this.scale = 1.0,
    this.decodePx,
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
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode: decode),
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<NeteaseNetworkImage>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    NeteaseNetworkImage key, {
    required ImageDecoderCallback decode,
  }) async {
    try {
      assert(key == this);
      final cache = ArtworkDiskCache.instance;
      final cached = await cache.read(key.url);
      if (cached != null) {
        try {
          return await _decode(cached, key.decodePx, decode);
        } catch (_) {
          // Truncated or corrupt entry: drop it and fetch again.
          await cache.remove(key.url);
        }
      }
      final bytes = await fetchImageBytes(
        key.url,
        fallbackUrl: key.fallbackUrl,
        headers: key.headers.isEmpty ? null : key.headers,
      );
      final codec = await _decode(bytes, key.decodePx, decode);
      unawaited(cache.write(key.url, bytes));
      return codec;
    } catch (_) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      rethrow;
    }
  }

  static Future<ui.Codec> _decode(
    Uint8List bytes,
    int? maxPx,
    ImageDecoderCallback decode,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    if (maxPx == null) return decode(buffer);
    return decode(
      buffer,
      getTargetSize: (width, height) {
        final shorter = math.min(width, height);
        if (shorter <= maxPx) {
          return ui.TargetImageSize(width: width, height: height);
        }
        final ratio = maxPx / shorter;
        return ui.TargetImageSize(
          width: math.max(1, (width * ratio).round()),
          height: math.max(1, (height * ratio).round()),
        );
      },
    );
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is NeteaseNetworkImage &&
        other.url == url &&
        other.fallbackUrl == fallbackUrl &&
        other.scale == scale &&
        other.decodePx == decodePx &&
        mapEquals(other.headers, headers);
  }

  @override
  int get hashCode => Object.hash(
        url,
        fallbackUrl,
        scale,
        decodePx,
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

  /// Keeps the previous cover until the next one has loaded. Meant for
  /// now-playing surfaces; list rows must not show another song's cover.
  final bool gapless;

  const AlbumArt({
    super.key,
    required this.url,
    required this.size,
    this.borderRadius = 8,
    this.withShadow = false,
    this.gapless = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final px = NeteaseNetworkImage.bucketPx(
      size,
      MediaQuery.devicePixelRatioOf(context),
    );
    final resolved = NeteaseNetworkImage.resolveArtworkUrl(url, targetPx: px);

    final child = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: resolved.primary.isEmpty
          ? _placeholder(p)
          : Image(
              image: NeteaseNetworkImage(
                resolved.primary,
                fallbackUrl: resolved.fallback,
                decodePx: px,
              ),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: gapless,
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
            blurRadius: size < 130 ? 10 : 20,
            offset: Offset(0, size < 130 ? 5 : 10),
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

/// Small cover that is marked while its song is the current one.
class NowPlayingArt extends StatelessWidget {
  final String url;
  final double size;
  final bool isCurrent;

  const NowPlayingArt({
    super.key,
    required this.url,
    required this.size,
    required this.isCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final art = AlbumArt(url: url, size: size, borderRadius: 6);
    if (!isCurrent) return art;
    return Stack(
      children: [
        art,
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x73000000),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              CupertinoIcons.waveform,
              size: size * 0.46,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}
