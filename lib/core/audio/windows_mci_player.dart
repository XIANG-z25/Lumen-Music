import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef _MciSendStringWNative = Uint32 Function(
  Pointer<Utf16> lpszCommand,
  Pointer<Utf16> lpszReturnString,
  Uint32 cchReturn,
  IntPtr hwndCallback,
);
typedef _MciSendStringWDart = int Function(
  Pointer<Utf16> lpszCommand,
  Pointer<Utf16> lpszReturnString,
  int cchReturn,
  int hwndCallback,
);

typedef _MciGetErrorStringWNative = Int32 Function(
  Uint32 mcierr,
  Pointer<Utf16> pszText,
  Uint32 cchText,
);
typedef _MciGetErrorStringWDart = int Function(
  int mcierr,
  Pointer<Utf16> pszText,
  int cchText,
);

class WindowsMciPlayer {
  static const String _alias = 'acm_bgm';

  final DynamicLibrary _winmm = DynamicLibrary.open('winmm.dll');
  late final _MciSendStringWDart _mciSendString = _winmm
      .lookupFunction<_MciSendStringWNative, _MciSendStringWDart>(
    'mciSendStringW',
  );
  late final _MciGetErrorStringWDart _mciGetErrorString = _winmm
      .lookupFunction<_MciGetErrorStringWNative, _MciGetErrorStringWDart>(
    'mciGetErrorStringW',
  );

  final _playingController = StreamController<bool>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _completedController = StreamController<void>.broadcast();

  Stream<bool> get onPlayingChanged => _playingController.stream;
  Stream<Duration> get onPositionChanged => _positionController.stream;
  Stream<Duration> get onDurationChanged => _durationController.stream;
  Stream<void> get onCompleted => _completedController.stream;

  Timer? _pollTimer;
  bool _isOpen = false;
  bool _isPlaying = false;
  double _volume = 0.85;
  Duration _duration = Duration.zero;

  (int, String) _send(String command) {
    final cmdPtr = command.toNativeUtf16();
    final retPtr = calloc<Uint16>(256).cast<Utf16>();
    try {
      final err = _mciSendString(cmdPtr, retPtr, 256, 0);
      final out = retPtr.toDartString();
      return (err, out);
    } finally {
      calloc.free(cmdPtr);
      calloc.free(retPtr);
    }
  }

  String _errorText(int code) {
    final buf = calloc<Uint16>(256).cast<Utf16>();
    try {
      _mciGetErrorString(code, buf, 256);
      return buf.toDartString();
    } finally {
      calloc.free(buf);
    }
  }

  Future<void> playFile(String filePath) async {
    stop();
    final (openErr, _) = _send('open "$filePath" type mpegvideo alias $_alias');
    if (openErr != 0) {
      throw Exception('MCI open failed ($openErr): ${_errorText(openErr)}');
    }
    _isOpen = true;
    _send('set $_alias time format milliseconds');
    _applyVolume();

    final (_, lenStr) = _send('status $_alias length');
    final lenMs = int.tryParse(lenStr.trim()) ?? 0;
    if (lenMs > 0) {
      _duration = Duration(milliseconds: lenMs);
      _durationController.add(_duration);
    }

    final (playErr, _) = _send('play $_alias');
    if (playErr != 0) {
      throw Exception('MCI play failed ($playErr): ${_errorText(playErr)}');
    }
    _isPlaying = true;
    _playingController.add(true);
    _startPolling();
  }

  void pause() {
    if (!_isOpen) return;
    _send('pause $_alias');
    _isPlaying = false;
    _playingController.add(false);
  }

  void resume() {
    if (!_isOpen) return;
    _send('resume $_alias');
    _isPlaying = true;
    _playingController.add(true);
  }

  void togglePlayPause() {
    if (_isPlaying) {
      pause();
    } else {
      resume();
    }
  }

  void seek(Duration position) {
    if (!_isOpen) return;
    final ms = position.inMilliseconds.clamp(
      0,
      _duration.inMilliseconds > 0 ? _duration.inMilliseconds : 1 << 30,
    );
    _send('seek $_alias to $ms');
    if (_isPlaying) {
      _send('play $_alias');
    }
    _positionController.add(Duration(milliseconds: ms));
  }

  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    if (_isOpen) {
      _applyVolume();
    }
  }

  void _applyVolume() {
    final mciVol = (_volume * 1000).round().clamp(0, 1000);
    _send('setaudio $_alias volume to $mciVol');
  }

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_isOpen) {
      _send('close $_alias');
      _isOpen = false;
    }
    _isPlaying = false;
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_isOpen) return;
      final (_, posStr) = _send('status $_alias position');
      final posMs = int.tryParse(posStr.trim()) ?? 0;
      _positionController.add(Duration(milliseconds: posMs));

      final (_, modeStr) = _send('status $_alias mode');
      final mode = modeStr.trim().toLowerCase();
      if (mode == 'stopped' && _isPlaying) {
        _isPlaying = false;
        _playingController.add(false);
        _completedController.add(null);
      }
    });
  }

  void dispose() {
    stop();
    _playingController.close();
    _positionController.close();
    _durationController.close();
    _completedController.close();
  }
}
