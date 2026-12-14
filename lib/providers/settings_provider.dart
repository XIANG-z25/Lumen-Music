import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/system/android_system_service.dart';
import '../core/system/app_paths.dart';
import '../core/system/windows_hotkey_service.dart';
import '../core/system/windows_startup_service.dart';
import '../core/system/windows_tray_service.dart';
import '../models/music_models.dart';
import '../models/settings_models.dart';
import 'auth_provider.dart';
import 'navigation_provider.dart';
import 'player_provider.dart';

class SettingsState {
  final AppThemePreference themePreference;
  final int accentColorValue;
  final bool aggregationMode;
  final MusicPlatform activePlatform;
  final bool launchAtStartup;
  final bool showLyricTranslation;
  final double lyricFontScale;
  final bool enableShortcuts;
  final bool enableGlobalHotkeys;
  final Map<ShortcutAction, ShortcutBinding> shortcuts;
  final Duration? sleepTimerRemaining;
  final bool sleepAfterCurrentTrack;
  final SleepTimerAction sleepTimerAction;
  final CloseButtonBehavior closeButtonBehavior;
  final int cacheSizeBytes;
  final int cacheFileCount;
  final List<ShortcutAction> globalHotkeyConflicts;
  final String? statusMessage;

  const SettingsState({
    this.themePreference = AppThemePreference.dark,
    this.accentColorValue = 0xFFFA243C,
    this.aggregationMode = false,
    this.activePlatform = MusicPlatform.netease,
    this.launchAtStartup = false,
    this.showLyricTranslation = true,
    this.lyricFontScale = 1.0,
    this.enableShortcuts = true,
    this.enableGlobalHotkeys = true,
    this.shortcuts = const {},
    this.sleepTimerRemaining,
    this.sleepAfterCurrentTrack = false,
    this.sleepTimerAction = SleepTimerAction.pause,
    this.closeButtonBehavior = CloseButtonBehavior.minimizeToTray,
    this.cacheSizeBytes = 0,
    this.cacheFileCount = 0,
    this.globalHotkeyConflicts = const [],
    this.statusMessage,
  });

  Color get accentColor => Color(accentColorValue);

  bool get hasActiveSleepTimer =>
      sleepTimerRemaining != null || sleepAfterCurrentTrack;

  SettingsState copyWith({
    AppThemePreference? themePreference,
    int? accentColorValue,
    bool? aggregationMode,
    MusicPlatform? activePlatform,
    bool? launchAtStartup,
    bool? showLyricTranslation,
    double? lyricFontScale,
    bool? enableShortcuts,
    bool? enableGlobalHotkeys,
    Map<ShortcutAction, ShortcutBinding>? shortcuts,
    Duration? sleepTimerRemaining,
    bool clearSleepTimerRemaining = false,
    bool? sleepAfterCurrentTrack,
    SleepTimerAction? sleepTimerAction,
    CloseButtonBehavior? closeButtonBehavior,
    int? cacheSizeBytes,
    int? cacheFileCount,
    List<ShortcutAction>? globalHotkeyConflicts,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return SettingsState(
      themePreference: themePreference ?? this.themePreference,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      aggregationMode: aggregationMode ?? this.aggregationMode,
      activePlatform: activePlatform ?? this.activePlatform,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      showLyricTranslation: showLyricTranslation ?? this.showLyricTranslation,
      lyricFontScale: lyricFontScale ?? this.lyricFontScale,
      enableShortcuts: enableShortcuts ?? this.enableShortcuts,
      enableGlobalHotkeys: enableGlobalHotkeys ?? this.enableGlobalHotkeys,
      shortcuts: shortcuts ?? this.shortcuts,
      sleepTimerRemaining: clearSleepTimerRemaining
          ? null
          : (sleepTimerRemaining ?? this.sleepTimerRemaining),
      sleepAfterCurrentTrack:
          sleepAfterCurrentTrack ?? this.sleepAfterCurrentTrack,
      sleepTimerAction: sleepTimerAction ?? this.sleepTimerAction,
      closeButtonBehavior: closeButtonBehavior ?? this.closeButtonBehavior,
      cacheSizeBytes: cacheSizeBytes ?? this.cacheSizeBytes,
      cacheFileCount: cacheFileCount ?? this.cacheFileCount,
      globalHotkeyConflicts:
          globalHotkeyConflicts ?? this.globalHotkeyConflicts,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}

class SettingsNotifier extends Notifier<SettingsState> {
  final WindowsHotkeyService _hotkeyService = WindowsHotkeyService();
  Timer? _sleepCountdownTimer;

  @override
  SettingsState build() {
    ref.listen<int>(
      playerProvider.select((p) => p.completedCount),
      (prev, next) {
        if (prev != null && next > prev && state.sleepAfterCurrentTrack) {
          unawaited(_executeSleepTimerAction());
        }
      },
    );

    ref.onDispose(() {
      _sleepCountdownTimer?.cancel();
      unawaited(_hotkeyService.stop());
    });

    Future.microtask(_init);
    return SettingsState(shortcuts: ShortcutBinding.defaultBindings());
  }

  Future<File?> _getWindowsSettingsFile() async {
    if (!Platform.isWindows) return null;
    try {
      final dir = await AppPaths.getDataDir();
      if (dir == null) return null;
      return File(AppPaths.join(dir.path, 'settings.json'));
    } catch (_) {
      return null;
    }
  }

  Future<Directory?> _getAudioCacheDir() => AppPaths.getAudioCacheDir();

  Future<void> _init() async {
    final defaults = ShortcutBinding.defaultBindings();
    Map<String, dynamic> map = {};

    try {
      if (Platform.isWindows) {
        final file = await _getWindowsSettingsFile();
        if (file != null && await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            map = decoded;
          }
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('app_settings');
        if (raw != null) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            map = decoded;
          }
        }
      }
    } catch (_) {}

    final parsedShortcuts = Map<ShortcutAction, ShortcutBinding>.from(defaults);
    final rawShortcuts = map['shortcuts'];
    if (rawShortcuts is Map<String, dynamic>) {
      for (final action in ShortcutAction.values) {
        final entry = rawShortcuts[action.id];
        if (entry is Map<String, dynamic>) {
          final binding = ShortcutBinding.fromJson(entry);
          if (binding.keyId != 0) {
            parsedShortcuts[action] = binding;
          }
        }
      }
    }

    final startupEnabled = await WindowsStartupService.isEnabled();

    state = state.copyWith(
      themePreference:
          AppThemePreference.fromId(map['themePreference']?.toString()),
      accentColorValue:
          (map['accentColorValue'] as num?)?.toInt() ?? 0xFFFA243C,
      aggregationMode: map['aggregationMode'] == true,
      activePlatform: MusicPlatform.fromCode(map['activePlatform']?.toString()),
      launchAtStartup: startupEnabled,
      showLyricTranslation: map['showLyricTranslation'] != false,
      lyricFontScale: (map['lyricFontScale'] as num?)?.toDouble() ?? 1.0,
      enableShortcuts: map['enableShortcuts'] != false,
      enableGlobalHotkeys: map['enableGlobalHotkeys'] != false,
      sleepTimerAction:
          SleepTimerAction.fromId(map['sleepTimerAction']?.toString()),
      closeButtonBehavior:
          CloseButtonBehavior.fromId(map['closeButtonBehavior']?.toString()),
      shortcuts: parsedShortcuts,
    );

    await Future.wait([
      _syncGlobalHotkeys(),
      refreshCacheStats(),
      WindowsTrayService.instance.setCloseBehavior(
        state.closeButtonBehavior == CloseButtonBehavior.minimizeToTray,
      ),
    ]);
  }

  Future<void> _persist() async {
    final shortcutsMap = <String, dynamic>{
      for (final entry in state.shortcuts.entries)
        entry.key.id: entry.value.toJson(),
    };

    try {
      if (Platform.isWindows) {
        final file = await _getWindowsSettingsFile();
        if (file == null) return;
        Map<String, dynamic> existing = {};
        if (await file.exists()) {
          try {
            final decoded = jsonDecode(await file.readAsString());
            if (decoded is Map<String, dynamic>) {
              existing = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
        }
        existing.addAll({
          'themePreference': state.themePreference.id,
          'accentColorValue': state.accentColorValue,
          'aggregationMode': state.aggregationMode,
          'activePlatform': state.activePlatform.code,
          'showLyricTranslation': state.showLyricTranslation,
          'lyricFontScale': state.lyricFontScale,
          'enableShortcuts': state.enableShortcuts,
          'enableGlobalHotkeys': state.enableGlobalHotkeys,
          'sleepTimerAction': state.sleepTimerAction.id,
          'closeButtonBehavior': state.closeButtonBehavior.id,
          'shortcuts': shortcutsMap,
        });
        await file.writeAsString(jsonEncode(existing));
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'app_settings',
          jsonEncode({
            'themePreference': state.themePreference.id,
            'accentColorValue': state.accentColorValue,
            'aggregationMode': state.aggregationMode,
            'activePlatform': state.activePlatform.code,
            'showLyricTranslation': state.showLyricTranslation,
            'lyricFontScale': state.lyricFontScale,
            'enableShortcuts': state.enableShortcuts,
            'enableGlobalHotkeys': state.enableGlobalHotkeys,
            'sleepTimerAction': state.sleepTimerAction.id,
            'closeButtonBehavior': state.closeButtonBehavior.id,
            'shortcuts': shortcutsMap,
          }),
        );
      }
    } catch (_) {}
  }

  Future<void> _syncGlobalHotkeys() async {
    final active = state.enableShortcuts && state.enableGlobalHotkeys;
    final conflicts = await _hotkeyService.syncBindings(
      enabled: active,
      bindings: state.shortcuts,
      onTriggered: triggerShortcutAction,
    );
    state = state.copyWith(globalHotkeyConflicts: conflicts);
  }

  void triggerShortcutAction(ShortcutAction action) {
    final playerNotifier = ref.read(playerProvider.notifier);
    switch (action) {
      case ShortcutAction.playPause:
        unawaited(playerNotifier.togglePlayPause());
      case ShortcutAction.previous:
        unawaited(playerNotifier.previous());
      case ShortcutAction.next:
        unawaited(playerNotifier.next());
      case ShortcutAction.volumeUp:
        unawaited(playerNotifier.adjustVolume(0.08));
      case ShortcutAction.volumeDown:
        unawaited(playerNotifier.adjustVolume(-0.08));
      case ShortcutAction.toggleMute:
        unawaited(playerNotifier.toggleMute());
      case ShortcutAction.toggleLyrics:
        ref.read(navigationProvider.notifier).toggleLyricsOverlay();
      case ShortcutAction.toggleLike:
        final song = ref.read(playerProvider).currentSong;
        final auth = ref.read(authProvider);
        if (song != null && auth.isPlatformLoggedIn(song.platform)) {
          unawaited(ref.read(authProvider.notifier).toggleLikeSong(song));
        }
    }
  }

  Future<void> setAggregationMode(bool enabled) async {
    state = state.copyWith(aggregationMode: enabled);
    await _persist();
  }

  Future<void> setActivePlatform(MusicPlatform platform) async {
    state = state.copyWith(activePlatform: platform);
    await _persist();
  }

  Future<void> setThemePreference(AppThemePreference pref) async {
    state = state.copyWith(themePreference: pref);
    await _persist();
  }

  Future<void> setAccentColor(Color color) async {
    state = state.copyWith(accentColorValue: color.toARGB32());
    await _persist();
  }

  Future<void> setShowLyricTranslation(bool show) async {
    state = state.copyWith(showLyricTranslation: show);
    await _persist();
  }

  Future<void> setLyricFontScale(double scale) async {
    state = state.copyWith(lyricFontScale: scale.clamp(0.8, 1.35));
    await _persist();
  }

  Future<void> setLaunchAtStartup(bool enabled) async {
    final result = await WindowsStartupService.setEnabled(enabled);
    if (result.success) {
      state = state.copyWith(
        launchAtStartup: enabled,
        statusMessage: enabled ? '已开启开机自动运行' : '已关闭开机自动运行',
      );
    } else {
      state = state.copyWith(
        statusMessage: result.error ?? '设置开机自启失败',
      );
    }
  }

  Future<void> setShortcutsEnabled(bool enabled) async {
    state = state.copyWith(enableShortcuts: enabled);
    await _persist();
    await _syncGlobalHotkeys();
  }

  Future<void> setGlobalHotkeysEnabled(bool enabled) async {
    state = state.copyWith(enableGlobalHotkeys: enabled);
    await _persist();
    await _syncGlobalHotkeys();
  }

  Future<void> updateShortcut(
    ShortcutAction action,
    ShortcutBinding binding,
  ) async {
    final updated = Map<ShortcutAction, ShortcutBinding>.from(state.shortcuts);
    // Clear duplicate binding on any other action to avoid conflict
    updated.removeWhere((k, v) => k != action && v == binding);
    updated[action] = binding;
    state = state.copyWith(shortcuts: updated);
    await _persist();
    await _syncGlobalHotkeys();
  }

  Future<void> clearShortcut(ShortcutAction action) async {
    final updated = Map<ShortcutAction, ShortcutBinding>.from(state.shortcuts);
    updated.remove(action);
    state = state.copyWith(shortcuts: updated);
    await _persist();
    await _syncGlobalHotkeys();
  }

  Future<void> resetDefaultShortcuts() async {
    state = state.copyWith(shortcuts: ShortcutBinding.defaultBindings());
    await _persist();
    await _syncGlobalHotkeys();
  }

  // ---------------------------------------------------------------------------
  // Sleep Timer
  // ---------------------------------------------------------------------------

  void startSleepTimer(Duration duration) {
    _sleepCountdownTimer?.cancel();
    state = state.copyWith(
      sleepTimerRemaining: duration,
      sleepAfterCurrentTrack: false,
      statusMessage: '已设置 ${duration.inMinutes} 分钟后${state.sleepTimerAction.label}',
    );
    _sleepCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = state.sleepTimerRemaining;
      if (rem == null) {
        _sleepCountdownTimer?.cancel();
        return;
      }
      if (rem.inSeconds <= 1) {
        _sleepCountdownTimer?.cancel();
        unawaited(_executeSleepTimerAction());
      } else {
        state = state.copyWith(
          sleepTimerRemaining: Duration(seconds: rem.inSeconds - 1),
        );
      }
    });
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    _sleepCountdownTimer?.cancel();
    state = state.copyWith(
      clearSleepTimerRemaining: true,
      sleepAfterCurrentTrack: enabled,
      statusMessage: enabled
          ? '将在当前歌曲播完后${state.sleepTimerAction.label}'
          : '已取消定时关闭',
    );
  }

  Future<void> setSleepTimerAction(SleepTimerAction action) async {
    state = state.copyWith(sleepTimerAction: action);
    await _persist();
  }

  Future<void> setCloseButtonBehavior(CloseButtonBehavior behavior) async {
    state = state.copyWith(
      closeButtonBehavior: behavior,
      statusMessage: behavior == CloseButtonBehavior.minimizeToTray
          ? '点击关闭按钮将最小化到右下角系统托盘'
          : '点击关闭按钮将直接退出客户端',
    );
    await WindowsTrayService.instance.setCloseBehavior(
      behavior == CloseButtonBehavior.minimizeToTray,
    );
    await _persist();
  }

  void cancelSleepTimer() {
    _sleepCountdownTimer?.cancel();
    state = state.copyWith(
      clearSleepTimerRemaining: true,
      sleepAfterCurrentTrack: false,
      statusMessage: '已取消定时关闭',
    );
  }

  Future<void> _executeSleepTimerAction() async {
    final action = state.sleepTimerAction;
    state = state.copyWith(
      clearSleepTimerRemaining: true,
      sleepAfterCurrentTrack: false,
    );
    if (action == SleepTimerAction.pause) {
      await ref.read(playerProvider.notifier).pausePlayback();
      state = state.copyWith(statusMessage: '定时时间到，已暂停播放');
    } else {
      await ref.read(playerProvider.notifier).disposeAudioForExit();
      if (Platform.isWindows) {
        await WindowsTrayService.instance.exitApp();
        return;
      }
      if (Platform.isAndroid) {
        await AndroidAudioService.instance.stopService();
        await SystemNavigator.pop();
        return;
      }
      exit(0);
    }
  }

  // ---------------------------------------------------------------------------
  // Audio Cache
  // ---------------------------------------------------------------------------

  Future<void> refreshCacheStats() async {
    final dir = await _getAudioCacheDir();
    if (dir == null) {
      state = state.copyWith(cacheSizeBytes: 0, cacheFileCount: 0);
      return;
    }
    var bytes = 0;
    var count = 0;
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          bytes += await entity.length();
          count++;
        }
      }
    } catch (_) {}
    state = state.copyWith(cacheSizeBytes: bytes, cacheFileCount: count);
  }

  Future<void> clearAudioCache() async {
    final dir = await _getAudioCacheDir();
    if (dir == null) return;
    var deleted = 0;
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
            deleted++;
          } catch (_) {
            // Currently playing file may be locked by Windows/libmpv; skip it.
          }
        }
      }
    } catch (_) {}
    await refreshCacheStats();
    state = state.copyWith(statusMessage: '已清理 $deleted 首缓存音频');
  }

  void clearStatusMessage() {
    state = state.copyWith(clearStatusMessage: true);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, SettingsState>(
  SettingsNotifier.new,
);
