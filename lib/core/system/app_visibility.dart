import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Whether any part of the app's UI can currently be seen.
///
/// Work that only feeds the screen (progress ticks, countdowns) should stop
/// while this is `false`.
class AppVisibility {
  AppVisibility._();

  static final AppVisibility instance = AppVisibility._();

  final ValueNotifier<bool> _visible = ValueNotifier<bool>(true);
  AppLifecycleListener? _listener;

  ValueListenable<bool> get visible {
    _listener ??= AppLifecycleListener(onStateChange: _onStateChange);
    return _visible;
  }

  void _onStateChange(AppLifecycleState state) {
    _visible.value = switch (state) {
      // `inactive` also covers an unfocused but visible split-screen window.
      AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached =>
        false,
    };
  }
}
