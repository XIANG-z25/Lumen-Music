import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

/// Switches libmpv's `time-pos` change events on and off.
///
/// media_kit subscribes to them for the lifetime of the player, and every event
/// wakes the Dart isolate. With the screen off that is the largest avoidable
/// wake-up source of the whole app.
class MediaKitPositionSource {
  MediaKitPositionSource(this._player);

  static const String _property = 'time-pos';

  final Player _player;
  bool _observed = true;

  NativePlayer? get _native {
    final platform = _player.platform;
    if (platform is! NativePlayer || platform.disposed) return null;
    return platform;
  }

  Future<void> setObserved(bool observed) async {
    if (_observed == observed) return;
    _observed = observed;
    try {
      await _native?.waitForPlayerInitialization;
      final native = _native;
      // A newer call may have changed its mind while waiting.
      if (native == null || native.ctx == nullptr || _observed != observed) {
        return;
      }
      // media_kit registers its own observers with the name's hash code as id.
      final id = _property.hashCode;
      if (!observed) {
        native.mpv.mpv_unobserve_property(native.ctx, id);
        return;
      }
      final name = _property.toNativeUtf8();
      native.mpv.mpv_observe_property(
        native.ctx,
        id,
        name.cast(),
        mpv.mpv_format.MPV_FORMAT_DOUBLE,
      );
      calloc.free(name);
    } catch (_) {
      // Worst case the events stay on, which only costs power.
    }
  }

  /// Reads the exact position once. `null` while nothing is loaded.
  Future<Duration?> read() async {
    try {
      final raw = await _native?.getProperty(_property);
      final seconds = double.tryParse(raw ?? '');
      if (seconds == null || !seconds.isFinite || seconds < 0) return null;
      return Duration(microseconds: (seconds * 1e6).round());
    } catch (_) {
      return null;
    }
  }
}
