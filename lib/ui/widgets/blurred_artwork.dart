import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'album_art.dart';

/// Blurred cover backdrop that costs one textured quad per frame.
///
/// A full-screen `BackdropFilter` blurs again on every frame in which anything
/// above it moves, for example while lyrics scroll. The cover itself does not
/// change during a song, so it is blurred once into a tiny texture and then
/// only stretched; bilinear upscaling hides the low resolution.
class BlurredArtworkBackground extends StatefulWidget {
  final String url;

  const BlurredArtworkBackground({super.key, required this.url});

  @visibleForTesting
  static Future<ui.Image> blurToTexture(ui.Image source) async {
    const size = _textureSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const rect = Rect.fromLTWH(0, 0, size, size);
    final shorter =
        (source.width < source.height ? source.width : source.height)
            .toDouble();
    canvas.drawImageRect(
      source,
      Rect.fromCenter(
        center: Offset(source.width / 2, source.height / 2),
        width: shorter,
        height: shorter,
      ),
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: _sigma,
          sigmaY: _sigma,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.toInt(), size.toInt());
    } finally {
      picture.dispose();
    }
  }

  static const double _textureSize = 96;
  static const double _sigma = 5;

  @override
  State<BlurredArtworkBackground> createState() =>
      _BlurredArtworkBackgroundState();
}

class _BlurredArtworkBackgroundState extends State<BlurredArtworkBackground>
    with SingleTickerProviderStateMixin {
  /// Most recent textures (about 36 KB each), so reopening the player or going
  /// back one song shows the backdrop immediately.
  static final LinkedHashMap<String, ui.Image> _cache = LinkedHashMap();
  static const int _cacheLimit = 4;

  late final AnimationController _fade;

  ui.Image? _current;
  ui.Image? _previous;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  String _loadedUrl = '';

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _previous != null) {
          setState(_dropPrevious);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(covariant BlurredArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  @override
  void dispose() {
    _stopListening();
    _fade.dispose();
    _current?.dispose();
    _previous?.dispose();
    super.dispose();
  }

  void _dropPrevious() {
    _previous?.dispose();
    _previous = null;
  }

  void _stopListening() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _load() {
    if (_loadedUrl == widget.url) return;
    final url = _loadedUrl = widget.url;
    _stopListening();

    final cached = _cache.remove(url);
    if (cached != null) {
      _cache[url] = cached;
      _show(cached.clone());
      return;
    }

    final resolved = NeteaseNetworkImage.resolveArtworkUrl(url, targetPx: 120);
    if (resolved.primary.isEmpty) {
      _show(null);
      return;
    }
    final stream = NeteaseNetworkImage(
      resolved.primary,
      fallbackUrl: resolved.fallback,
      decodePx: 120,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        _stopListening();
        unawaited(_blurAndShow(url, info));
      },
      onError: (_, _) => _stopListening(),
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _blurAndShow(String url, ImageInfo info) async {
    final ui.Image texture;
    try {
      texture = await BlurredArtworkBackground.blurToTexture(info.image);
    } catch (_) {
      return;
    } finally {
      info.dispose();
    }
    _cache.remove(url)?.dispose();
    _cache[url] = texture;
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first)?.dispose();
    }
    if (mounted && widget.url == url) setState(() => _show(texture.clone()));
  }

  /// Callers are either about to build or wrap this in `setState`.
  void _show(ui.Image? image) {
    _dropPrevious();
    _previous = _current;
    _current = image;
    _fade.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_previous != null) _texture(_previous!),
          // RawImage applies the fade to its paint, so no offscreen layer.
          if (_current != null) _texture(_current!, opacity: _fade),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x8C000000), Color(0xC7000000)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _texture(ui.Image image, {Animation<double>? opacity}) => RawImage(
        image: image,
        fit: BoxFit.cover,
        opacity: opacity,
        filterQuality: FilterQuality.medium,
      );
}
