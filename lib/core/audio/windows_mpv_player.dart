import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _MpvCreateNative = Pointer<Void> Function();
typedef _MpvCreateDart = Pointer<Void> Function();

typedef _MpvInitializeNative = Int32 Function(Pointer<Void> ctx);
typedef _MpvInitializeDart = int Function(Pointer<Void> ctx);

typedef _MpvTerminateDestroyNative = Void Function(Pointer<Void> ctx);
typedef _MpvTerminateDestroyDart = void Function(Pointer<Void> ctx);

typedef _MpvSetOptionStringNative = Int32 Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
  Pointer<Utf8> data,
);
typedef _MpvSetOptionStringDart = int Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
  Pointer<Utf8> data,
);

typedef _MpvCommandStringNative = Int32 Function(
  Pointer<Void> ctx,
  Pointer<Utf8> args,
);
typedef _MpvCommandStringDart = int Function(
  Pointer<Void> ctx,
  Pointer<Utf8> args,
);

typedef _MpvSetPropertyStringNative = Int32 Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
  Pointer<Utf8> data,
);
typedef _MpvSetPropertyStringDart = int Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
  Pointer<Utf8> data,
);

typedef _MpvGetPropertyStringNative = Pointer<Utf8> Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
);
typedef _MpvGetPropertyStringDart = Pointer<Utf8> Function(
  Pointer<Void> ctx,
  Pointer<Utf8> name,
);

typedef _MpvFreeNative = Void Function(Pointer<Void> data);
typedef _MpvFreeDart = void Function(Pointer<Void> data);

/// Direct FFI wrapper around `libmpv-2.dll` for Windows lossless (FLAC/Hi-Res)
/// and compressed audio playback without temp-file dependencies.
class WindowsMpvPlayer {
  late final DynamicLibrary _dll;
  late final _MpvCreateDart _mpvCreate;
  late final _MpvInitializeDart _mpvInitialize;
  late final _MpvTerminateDestroyDart _mpvTerminateDestroy;
  late final _MpvSetOptionStringDart _mpvSetOptionString;
  late final _MpvCommandStringDart _mpvCommandString;
  late final _MpvSetPropertyStringDart _mpvSetPropertyString;
  late final _MpvGetPropertyStringDart _mpvGetPropertyString;
  late final _MpvFreeDart _mpvFree;

  Pointer<Void> _ctx = nullptr;
  Timer? _pollTimer;
  bool _isPlaying = false;
  bool _completedFired = false;
  double _volume = 0.85;

  final _playingController = StreamController<bool>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration>.broadcast();
  final _completedController = StreamController<void>.broadcast();

  Stream<bool> get onPlayingChanged => _playingController.stream;
  Stream<Duration> get onPositionChanged => _positionController.stream;
  Stream<Duration> get onDurationChanged => _durationController.stream;
  Stream<void> get onCompleted => _completedController.stream;

  WindowsMpvPlayer() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final dllPath = '$exeDir\\libmpv-2.dll';
    _dll = File(dllPath).existsSync()
        ? DynamicLibrary.open(dllPath)
        : DynamicLibrary.open('libmpv-2.dll');

    _mpvCreate = _dll.lookupFunction<_MpvCreateNative, _MpvCreateDart>(
      'mpv_create',
    );
    _mpvInitialize =
        _dll.lookupFunction<_MpvInitializeNative, _MpvInitializeDart>(
      'mpv_initialize',
    );
    _mpvTerminateDestroy = _dll.lookupFunction<_MpvTerminateDestroyNative,
        _MpvTerminateDestroyDart>('mpv_terminate_destroy');
    _mpvSetOptionString = _dll.lookupFunction<_MpvSetOptionStringNative,
        _MpvSetOptionStringDart>('mpv_set_option_string');
    _mpvCommandString =
        _dll.lookupFunction<_MpvCommandStringNative, _MpvCommandStringDart>(
      'mpv_command_string',
    );
    _mpvSetPropertyString = _dll.lookupFunction<_MpvSetPropertyStringNative,
        _MpvSetPropertyStringDart>('mpv_set_property_string');
    _mpvGetPropertyString = _dll.lookupFunction<_MpvGetPropertyStringNative,
        _MpvGetPropertyStringDart>('mpv_get_property_string');
    _mpvFree = _dll.lookupFunction<_MpvFreeNative, _MpvFreeDart>('mpv_free');

    _ctx = _mpvCreate();
    _setOption('vo', 'null');
    _setOption('vid', 'no');
    _setOption('keep-open', 'yes');
    _setOption('terminal', 'no');
    final rc = _mpvInitialize(_ctx);
    if (rc < 0) {
      throw StateError('mpv_initialize failed with code $rc');
    }
    setVolume(_volume);
  }

  void _setOption(String name, String value) {
    final n = name.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      _mpvSetOptionString(_ctx, n, v);
    } finally {
      calloc.free(n);
      calloc.free(v);
    }
  }

  void _setProperty(String name, String value) {
    if (_ctx == nullptr) return;
    final n = name.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      _mpvSetPropertyString(_ctx, n, v);
    } finally {
      calloc.free(n);
      calloc.free(v);
    }
  }

  String? _getProperty(String name) {
    if (_ctx == nullptr) return null;
    final n = name.toNativeUtf8();
    try {
      final ptr = _mpvGetPropertyString(_ctx, n);
      if (ptr == nullptr) return null;
      final value = ptr.toDartString();
      _mpvFree(ptr.cast());
      return value;
    } finally {
      calloc.free(n);
    }
  }

  int _command(String cmd) {
    if (_ctx == nullptr) return -1;
    final c = cmd.toNativeUtf8();
    try {
      return _mpvCommandString(_ctx, c);
    } finally {
      calloc.free(c);
    }
  }

  Future<void> playFile(String filePath) async {
    _completedFired = false;
    final escaped = filePath.replaceAll(r'\', '/').replaceAll('"', r'\"');
    final rc = _command('loadfile "$escaped" replace');
    if (rc < 0) {
      throw Exception('mpv loadfile failed with code $rc');
    }
    _setProperty('pause', 'no');
    setVolume(_volume);
    _isPlaying = true;
    _playingController.add(true);
    _startPolling();
  }

  void pause() {
    _setProperty('pause', 'yes');
    _isPlaying = false;
    _playingController.add(false);
  }

  void resume() {
    _setProperty('pause', 'no');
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
    final seconds = position.inMilliseconds / 1000.0;
    _command('seek $seconds absolute');
    _completedFired = false;
    _positionController.add(position);
  }

  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    _setProperty('volume', (_volume * 100).round().toString());
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_ctx == nullptr) return;

      final posStr = _getProperty('time-pos');
      if (posStr != null) {
        final sec = double.tryParse(posStr);
        if (sec != null && sec >= 0) {
          _positionController.add(Duration(milliseconds: (sec * 1000).round()));
        }
      }

      final durStr = _getProperty('duration');
      if (durStr != null) {
        final sec = double.tryParse(durStr);
        if (sec != null && sec > 0) {
          _durationController.add(Duration(milliseconds: (sec * 1000).round()));
        }
      }

      final eofStr = _getProperty('eof-reached');
      if (eofStr == 'yes' && !_completedFired) {
        _completedFired = true;
        _isPlaying = false;
        _playingController.add(false);
        _completedController.add(null);
      }
    });
  }

  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_ctx != nullptr) {
      _setProperty('pause', 'yes');
      _command('stop');
      _mpvTerminateDestroy(_ctx);
      _ctx = nullptr;
    }
    _playingController.close();
    _positionController.close();
    _durationController.close();
    _completedController.close();
  }
}
