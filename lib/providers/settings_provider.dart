import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/recommend/music_taste.dart';
import '../core/recommend/song_mixer.dart';
import '../core/system/android_system_service.dart';
import '../core/system/app_paths.dart';
import '../core/system/app_visibility.dart';
import '../core/system/desktop_lyrics_service.dart';
import '../core/system/windows_hotkey_service.dart';
import '../core/system/windows_startup_service.dart';
import '../core/system/windows_tray_service.dart';
import '../models/music_models.dart';
import '../models/settings_models.dart';
import 'auth_provider.dart';
import 'navigation_provider.dart';
import 'player_provider.dart';

const int _defaultAccent = 0xFFF8566C;

/// Raised when the default colours change. Settings always store a colour, so
/// this tells a choice apart from an old default.
const int _paletteVersion = 2;
const int _firstDefaultAccent = 0xFFFA243C;

int _readAccent(Map<String, dynamic> map) {
  final saved = (map['accentColorValue'] as num?)?.toInt();
  final isOldDefault =
      map['paletteVersion'] == null && saved == _firstDefaultAccent;
  return saved == null || isOldDefault ? _defaultAccent : saved;
}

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

  /// The length that was chosen for the running countdown.
  final int? sleepTimerMinutes;

  /// Waiting for the song that is playing to end.
  final bool sleepAfterCurrentTrack;

  /// When time is up during a song, let it finish first.
  final bool sleepFinishTrack;
  final SleepTimerAction sleepTimerAction;
  final CloseButtonBehavior closeButtonBehavior;
  final List<String> searchHistory;
  final DesktopLyricsConfig desktopLyrics;
  final bool enableGlobalStatusBarLyrics;
  final GlobalStatusLyricMode globalStatusLyricMode;
  final bool enableInAppGlobalLyricBar;
  final bool androidLowPowerBlur;
  final RefreshRateMode refreshRateMode;

  /// Android: whether the notification is a player or a plain line of text.
  final bool notificationControls;

  /// Phones: the player shows a turning record instead of the square cover.
  final bool vinylPlayer;

  /// Phones: the bar at the bottom shows the current line of the lyrics.
  final bool miniPlayerLyrics;

  /// Opening the app carries on with the song it was closed on.
  final bool resumeOnLaunch;

  /// What the home page recommends. Never empty.
  final List<MusicTaste> tastes;
  final List<String> mutedArtists;
  final int audioCacheMaxBytes;
  final int openDesktopLyricsCustomizerSeq;
  final int cacheSizeBytes;
  final int cacheFileCount;
  final List<ShortcutAction> globalHotkeyConflicts;
  final String? statusMessage;

  const SettingsState({
    this.themePreference = AppThemePreference.dark,
    this.accentColorValue = _defaultAccent,
    this.aggregationMode = false,
    this.activePlatform = MusicPlatform.netease,
    this.launchAtStartup = false,
    this.showLyricTranslation = true,
    this.lyricFontScale = 1.0,
    this.enableShortcuts = true,
    this.enableGlobalHotkeys = true,
    this.shortcuts = const {},
    this.sleepTimerRemaining,
    this.sleepTimerMinutes,
    this.sleepAfterCurrentTrack = false,
    this.sleepFinishTrack = false,
    this.sleepTimerAction = SleepTimerAction.pause,
    this.closeButtonBehavior = CloseButtonBehavior.minimizeToTray,
    this.searchHistory = const [],
    this.desktopLyrics = const DesktopLyricsConfig(),
    this.enableGlobalStatusBarLyrics = true,
    this.globalStatusLyricMode = GlobalStatusLyricMode.subtitle,
    this.enableInAppGlobalLyricBar = true,
    this.androidLowPowerBlur = false,
    this.refreshRateMode = RefreshRateMode.smart,
    this.notificationControls = true,
    this.vinylPlayer = false,
    this.miniPlayerLyrics = false,
    this.resumeOnLaunch = true,
    this.tastes = MusicTaste.defaults,
    this.mutedArtists = const [],
    this.audioCacheMaxBytes = AppPaths.defaultAudioCacheLimitBytes,
    this.openDesktopLyricsCustomizerSeq = 0,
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
    int? sleepTimerMinutes,
    bool? sleepAfterCurrentTrack,
    bool? sleepFinishTrack,
    SleepTimerAction? sleepTimerAction,
    CloseButtonBehavior? closeButtonBehavior,
    List<String>? searchHistory,
    DesktopLyricsConfig? desktopLyrics,
    bool? enableGlobalStatusBarLyrics,
    GlobalStatusLyricMode? globalStatusLyricMode,
    bool? enableInAppGlobalLyricBar,
    bool? androidLowPowerBlur,
    RefreshRateMode? refreshRateMode,
    bool? notificationControls,
    bool? vinylPlayer,
    bool? miniPlayerLyrics,
    bool? resumeOnLaunch,
    List<MusicTaste>? tastes,
    List<String>? mutedArtists,
    int? audioCacheMaxBytes,
    int? openDesktopLyricsCustomizerSeq,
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
      sleepTimerMinutes: clearSleepTimerRemaining
          ? null
          : (sleepTimerMinutes ?? this.sleepTimerMinutes),
      sleepAfterCurrentTrack:
          sleepAfterCurrentTrack ?? this.sleepAfterCurrentTrack,
      sleepFinishTrack: sleepFinishTrack ?? this.sleepFinishTrack,
      sleepTimerAction: sleepTimerAction ?? this.sleepTimerAction,
      closeButtonBehavior: closeButtonBehavior ?? this.closeButtonBehavior,
      searchHistory: searchHistory ?? this.searchHistory,
      desktopLyrics: desktopLyrics ?? this.desktopLyrics,
      enableGlobalStatusBarLyrics:
          enableGlobalStatusBarLyrics ?? this.enableGlobalStatusBarLyrics,
      globalStatusLyricMode:
          globalStatusLyricMode ?? this.globalStatusLyricMode,
      enableInAppGlobalLyricBar:
          enableInAppGlobalLyricBar ?? this.enableInAppGlobalLyricBar,
      androidLowPowerBlur:
          androidLowPowerBlur ?? this.androidLowPowerBlur,
      refreshRateMode: refreshRateMode ?? this.refreshRateMode,
      notificationControls: notificationControls ?? this.notificationControls,
      vinylPlayer: vinylPlayer ?? this.vinylPlayer,
      miniPlayerLyrics: miniPlayerLyrics ?? this.miniPlayerLyrics,
      resumeOnLaunch: resumeOnLaunch ?? this.resumeOnLaunch,
      tastes: tastes ?? this.tastes,
      mutedArtists: mutedArtists ?? this.mutedArtists,
      audioCacheMaxBytes: audioCacheMaxBytes ?? this.audioCacheMaxBytes,
      openDesktopLyricsCustomizerSeq:
          openDesktopLyricsCustomizerSeq ?? this.openDesktopLyricsCustomizerSeq,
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
  DateTime? _sleepDeadline;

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
      _disarmSleepTimer();
      unawaited(_hotkeyService.stop());
      DesktopLyricsService.instance.dispose();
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

    final rawHistory = map['searchHistory'];
    final parsedHistory = rawHistory is List
        ? rawHistory
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(24)
            .toList()
        : const <String>[];

    final rawDesktopLyrics = map['desktopLyrics'];
    var parsedDesktopLyrics = rawDesktopLyrics is Map<String, dynamic>
        ? DesktopLyricsConfig.fromJson(rawDesktopLyrics)
        : (rawDesktopLyrics is Map
            ? DesktopLyricsConfig.fromJson(
                Map<String, dynamic>.from(rawDesktopLyrics),
              )
            : const DesktopLyricsConfig());
    if (Platform.isAndroid && parsedDesktopLyrics.enabled) {
      final hasPerm = await DesktopLyricsService.instance.hasOverlayPermission();
      if (!hasPerm) {
        parsedDesktopLyrics = parsedDesktopLyrics.copyWith(enabled: false);
      }
    }

    final startupEnabled = await WindowsStartupService.isEnabled();

    // Next to the system's own media card the player in the notification is a
    // duplicate, so there it starts switched off.
    final notificationControls = map['notificationControls'] as bool? ??
        !await AndroidAudioService.instance.hasSystemMediaCard();

    final rawMutedArtists = map['mutedArtists'];

    state = state.copyWith(
      themePreference:
          AppThemePreference.fromId(map['themePreference']?.toString()),
      accentColorValue: _readAccent(map),
      aggregationMode: map['aggregationMode'] == true,
      activePlatform: MusicPlatform.fromCode(map['activePlatform']?.toString()),
      launchAtStartup: startupEnabled,
      showLyricTranslation: map['showLyricTranslation'] != false,
      lyricFontScale: (map['lyricFontScale'] as num?)?.toDouble() ?? 1.0,
      enableShortcuts: map['enableShortcuts'] != false,
      enableGlobalHotkeys: map['enableGlobalHotkeys'] != false,
      sleepTimerAction:
          SleepTimerAction.fromId(map['sleepTimerAction']?.toString()),
      sleepFinishTrack: map['sleepFinishTrack'] == true,
      closeButtonBehavior:
          CloseButtonBehavior.fromId(map['closeButtonBehavior']?.toString()),
      searchHistory: parsedHistory,
      desktopLyrics: parsedDesktopLyrics,
      enableGlobalStatusBarLyrics: map['enableGlobalStatusBarLyrics'] != false,
      globalStatusLyricMode: GlobalStatusLyricMode.fromId(
        map['globalStatusLyricMode']?.toString(),
      ),
      enableInAppGlobalLyricBar: map['enableInAppGlobalLyricBar'] != false,
      androidLowPowerBlur: map['androidLowPowerBlur'] == true,
      refreshRateMode:
          RefreshRateMode.fromId(map['refreshRateMode']?.toString()),
      notificationControls: notificationControls,
      vinylPlayer: map['vinylPlayer'] == true,
      miniPlayerLyrics: map['miniPlayerLyrics'] == true,
      resumeOnLaunch: map['resumeOnLaunch'] != false,
      tastes: MusicTaste.listFromIds(map['tastes']),
      mutedArtists: [
        if (rawMutedArtists is List)
          for (final name in rawMutedArtists) name.toString(),
      ],
      audioCacheMaxBytes: (map['audioCacheMaxBytes'] as num?)?.toInt() ??
          AppPaths.defaultAudioCacheLimitBytes,
      shortcuts: parsedShortcuts,
    );

    // The queue comes back in any case; playing it is up to the setting.
    unawaited(
      ref
          .read(playerProvider.notifier)
          .restoreLastSession(autoPlay: state.resumeOnLaunch),
    );

    DesktopLyricsService.instance.init(onEvent: _handleDesktopLyricsEvent);
    if (Platform.isAndroid) {
      AndroidAudioService.instance.setUnlockDesktopLyricsHandler(
        () => unawaited(setDesktopLyricsLocked(false)),
      );
      AndroidAudioService.instance.setDesktopLyricsEnabledHandler(
        (enabled) => unawaited(setDesktopLyricsEnabled(enabled)),
      );
      unawaited(
        AndroidAudioService.instance.setRefreshRateMode(state.refreshRateMode),
      );
    }

    await AppPaths.pruneAudioCacheLru(maxBytes: state.audioCacheMaxBytes);

    await Future.wait([
      _syncGlobalHotkeys(),
      refreshCacheStats(),
      WindowsTrayService.instance.setCloseBehavior(
        state.closeButtonBehavior == CloseButtonBehavior.minimizeToTray,
      ),
      _syncDesktopLyricsNative(),
    ]);
  }

  Future<void> _persist() async {
    final shortcutsMap = <String, dynamic>{
      for (final entry in state.shortcuts.entries)
        entry.key.id: entry.value.toJson(),
    };
    final fields = <String, dynamic>{
      'themePreference': state.themePreference.id,
      'accentColorValue': state.accentColorValue,
      'paletteVersion': _paletteVersion,
      'aggregationMode': state.aggregationMode,
      'activePlatform': state.activePlatform.code,
      'showLyricTranslation': state.showLyricTranslation,
      'lyricFontScale': state.lyricFontScale,
      'enableShortcuts': state.enableShortcuts,
      'enableGlobalHotkeys': state.enableGlobalHotkeys,
      'sleepTimerAction': state.sleepTimerAction.id,
      'sleepFinishTrack': state.sleepFinishTrack,
      'closeButtonBehavior': state.closeButtonBehavior.id,
      'searchHistory': state.searchHistory,
      'desktopLyrics': state.desktopLyrics.toJson(),
      'enableGlobalStatusBarLyrics': state.enableGlobalStatusBarLyrics,
      'globalStatusLyricMode': state.globalStatusLyricMode.id,
      'enableInAppGlobalLyricBar': state.enableInAppGlobalLyricBar,
      'androidLowPowerBlur': state.androidLowPowerBlur,
      'refreshRateMode': state.refreshRateMode.id,
      'notificationControls': state.notificationControls,
      'vinylPlayer': state.vinylPlayer,
      'miniPlayerLyrics': state.miniPlayerLyrics,
      'resumeOnLaunch': state.resumeOnLaunch,
      'tastes': [for (final taste in state.tastes) taste.id],
      'mutedArtists': state.mutedArtists,
      'audioCacheMaxBytes': state.audioCacheMaxBytes,
      'shortcuts': shortcutsMap,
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
        existing.addAll(fields);
        await file.writeAsString(jsonEncode(existing));
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('app_settings', jsonEncode(fields));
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
      case ShortcutAction.toggleDesktopLyrics:
        unawaited(setDesktopLyricsEnabled(!state.desktopLyrics.enabled));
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

  Future<void> addSearchHistory(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    final updated = <String>[
      trimmed,
      ...state.searchHistory.where((e) => e.toLowerCase() != lower),
    ].take(24).toList();
    state = state.copyWith(searchHistory: updated);
    await _persist();
  }

  Future<void> removeSearchHistoryItem(String query) async {
    final updated = state.searchHistory.where((e) => e != query).toList();
    state = state.copyWith(searchHistory: updated);
    await _persist();
  }

  Future<void> clearSearchHistory() async {
    if (state.searchHistory.isEmpty) return;
    state = state.copyWith(searchHistory: const []);
    await _persist();
  }

  // ---------------------------------------------------------------------------
  // Desktop & Global Lyrics
  // ---------------------------------------------------------------------------

  Future<void> _syncDesktopLyricsNative() async {
    await DesktopLyricsService.instance.applyConfig(state.desktopLyrics);
    await DesktopLyricsService.instance.setVisible(state.desktopLyrics.enabled);
    ref.read(playerProvider.notifier).pushLyricsSnapshot();
  }

  void _handleDesktopLyricsEvent(String action, Map<String, dynamic> data) {
    final playerNotifier = ref.read(playerProvider.notifier);
    switch (action) {
      case 'playPause':
        unawaited(playerNotifier.togglePlayPause());
      case 'prev':
        unawaited(playerNotifier.previous());
      case 'next':
        unawaited(playerNotifier.next());
      case 'toggleLock':
        unawaited(setDesktopLyricsLocked(!state.desktopLyrics.locked));
      case 'close':
        unawaited(setDesktopLyricsEnabled(false));
      case 'openSettings':
        if (Platform.isWindows) {
          unawaited(WindowsTrayService.instance.showMainWindow());
        }
        requestOpenDesktopLyricsCustomizer();
      case 'positionChanged':
        final x = (data['x'] as num?)?.toDouble();
        final y = (data['y'] as num?)?.toDouble();
        final w = (data['width'] as num?)?.toDouble();
        final h = (data['height'] as num?)?.toDouble();
        state = state.copyWith(
          desktopLyrics: state.desktopLyrics.copyWith(
            windowX: x,
            windowY: y,
            windowWidth: w,
            windowHeight: h,
          ),
        );
        unawaited(_persist());
    }
  }

  Future<bool> setDesktopLyricsEnabled(bool enabled) async {
    if (enabled && Platform.isAndroid) {
      final hasPerm = await DesktopLyricsService.instance.hasOverlayPermission();
      if (!hasPerm) {
        await DesktopLyricsService.instance.requestOverlayPermission();
        state = state.copyWith(
          statusMessage: '请在系统设置中授予「显示在其他应用上层」权限后再次开启桌面歌词',
        );
        return false;
      }
    }
    final next = state.desktopLyrics.copyWith(enabled: enabled);
    state = state.copyWith(
      desktopLyrics: next,
      statusMessage: enabled ? '已开启桌面歌词' : '已关闭桌面歌词',
    );
    await _persist();
    await _syncDesktopLyricsNative();
    return true;
  }

  Future<void> setDesktopLyricsLocked(bool locked) async {
    final next = state.desktopLyrics.copyWith(locked: locked);
    state = state.copyWith(
      desktopLyrics: next,
      statusMessage: locked
          ? (Platform.isWindows
              ? '已锁定桌面歌词（可通过托盘图标或应用顶部按钮解锁）'
              : '已锁定悬浮歌词（可在通知栏或应用内解锁）')
          : '已解锁桌面歌词，可自由拖动调整位置',
    );
    await _persist();
    await _syncDesktopLyricsNative();
  }

  Future<void> updateDesktopLyricsConfig(DesktopLyricsConfig config) async {
    state = state.copyWith(desktopLyrics: config);
    await _persist();
    await DesktopLyricsService.instance.applyConfig(config);
    if (config.enabled) {
      ref.read(playerProvider.notifier).pushLyricsSnapshot();
    }
  }

  Future<void> resetDesktopLyricsConfig() async {
    final next = DesktopLyricsConfig(
      enabled: state.desktopLyrics.enabled,
      locked: false,
    );
    state = state.copyWith(
      desktopLyrics: next,
      statusMessage: '已恢复桌面歌词默认样式',
    );
    await _persist();
    await _syncDesktopLyricsNative();
  }

  Future<void> setEnableGlobalStatusBarLyrics(bool enabled) async {
    state = state.copyWith(enableGlobalStatusBarLyrics: enabled);
    await _persist();
    ref.read(playerProvider.notifier).pushLyricsSnapshot();
  }

  Future<void> setGlobalStatusLyricMode(GlobalStatusLyricMode mode) async {
    state = state.copyWith(globalStatusLyricMode: mode);
    await _persist();
    ref.read(playerProvider.notifier).pushLyricsSnapshot();
  }

  Future<void> setEnableInAppGlobalLyricBar(bool enabled) async {
    state = state.copyWith(enableInAppGlobalLyricBar: enabled);
    await _persist();
  }

  Future<void> setAndroidLowPowerBlur(bool enabled) async {
    state = state.copyWith(
      androidLowPowerBlur: enabled,
      statusMessage: enabled
          ? '已开启省电磨砂模式（禁用实时背景模糊）'
          : '已恢复常规磨砂视觉效果',
    );
    await _persist();
  }

  Future<void> setRefreshRateMode(RefreshRateMode mode) async {
    state = state.copyWith(refreshRateMode: mode);
    await AndroidAudioService.instance.setRefreshRateMode(mode);
    await _persist();
  }

  Future<void> setNotificationControls(bool enabled) async {
    state = state.copyWith(notificationControls: enabled);
    ref.read(playerProvider.notifier).pushLyricsSnapshot();
    await _persist();
  }

  Future<void> setVinylPlayer(bool enabled) async {
    state = state.copyWith(vinylPlayer: enabled);
    await _persist();
  }

  Future<void> setResumeOnLaunch(bool enabled) async {
    state = state.copyWith(resumeOnLaunch: enabled);
    await _persist();
  }

  Future<void> setMiniPlayerLyrics(bool enabled) async {
    state = state.copyWith(miniPlayerLyrics: enabled);
    await _persist();
  }

  Future<void> setTastes(Iterable<MusicTaste> tastes) async {
    final chosen = tastes.toSet();
    if (chosen.isEmpty) return;
    state = state.copyWith(
      tastes: MusicTaste.values.where(chosen.contains).toList(),
    );
    await _persist();
  }

  Future<void> setArtistMuted(String name, bool muted) async {
    final key = artistKey(name);
    state = state.copyWith(
      mutedArtists: [
        for (final other in state.mutedArtists)
          if (artistKey(other) != key) other,
        if (muted) name.trim(),
      ],
    );
    await _persist();
  }

  Future<void> setAudioCacheMaxBytes(int bytes) async {
    final safeBytes = bytes <= 0 ? 0 : bytes;
    state = state.copyWith(audioCacheMaxBytes: safeBytes);
    await _persist();
    if (safeBytes > 0) {
      await AppPaths.pruneAudioCacheLru(maxBytes: safeBytes);
      await refreshCacheStats();
    }
    final label = switch (safeBytes) {
      0 => '不限制',
      final b when b >= 1024 * 1024 * 1024 =>
        '${(b / (1024 * 1024 * 1024)).toStringAsFixed(b % (1024 * 1024 * 1024) == 0 ? 0 : 1)} GB',
      final b => '${(b / (1024 * 1024)).round()} MB',
    };
    state = state.copyWith(statusMessage: '已设置歌曲缓存上限为 $label');
  }

  void requestOpenDesktopLyricsCustomizer() {
    state = state.copyWith(
      openDesktopLyricsCustomizerSeq: state.openDesktopLyricsCustomizerSeq + 1,
    );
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

  void startSleepTimer(Duration duration, {bool announce = true}) {
    _disarmSleepTimer();
    ref.read(playerProvider.notifier).setStopAtTrackEnd(false);
    state = state.copyWith(
      sleepTimerRemaining: duration,
      sleepTimerMinutes: duration.inMinutes,
      sleepAfterCurrentTrack: false,
      statusMessage: announce
          ? '${formatSleepLength(duration.inMinutes)}后${state.sleepTimerAction.label}'
          : null,
    );
    _sleepDeadline = DateTime.now().add(duration);
    if (Platform.isAndroid) {
      AppVisibility.instance.visible.addListener(_armSleepTimer);
    }
    _armSleepTimer();
  }

  /// Ticks once per second while the countdown can be seen; in the background a
  /// single timer for the deadline is enough.
  void _armSleepTimer() {
    _sleepCountdownTimer?.cancel();
    final deadline = _sleepDeadline;
    if (deadline == null) return;
    if (Platform.isAndroid) {
      final left = deadline.difference(DateTime.now());
      if (!AppVisibility.instance.visible.value || left <= Duration.zero) {
        _sleepCountdownTimer = Timer(
          left.isNegative ? Duration.zero : left,
          () => unawaited(_onSleepDeadline()),
        );
        return;
      }
      state = state.copyWith(sleepTimerRemaining: left);
    }
    _sleepCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = state.sleepTimerRemaining;
      if (rem == null) {
        _sleepCountdownTimer?.cancel();
        return;
      }
      if (rem.inSeconds <= 1) {
        unawaited(_onSleepDeadline());
      } else {
        state = state.copyWith(
          sleepTimerRemaining: Duration(seconds: rem.inSeconds - 1),
        );
      }
    });
  }

  void _disarmSleepTimer() {
    _sleepCountdownTimer?.cancel();
    _sleepDeadline = null;
    if (Platform.isAndroid) {
      AppVisibility.instance.visible.removeListener(_armSleepTimer);
    }
  }

  void setSleepAfterCurrentTrack(bool enabled) {
    _disarmSleepTimer();
    ref.read(playerProvider.notifier).setStopAtTrackEnd(enabled);
    state = state.copyWith(
      clearSleepTimerRemaining: true,
      sleepAfterCurrentTrack: enabled,
      statusMessage: enabled
          ? '将在当前歌曲播完后${state.sleepTimerAction.label}'
          : '已取消定时关闭',
    );
  }

  Future<void> setSleepFinishTrack(bool enabled) async {
    state = state.copyWith(sleepFinishTrack: enabled);
    await _persist();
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

  void cancelSleepTimer({bool announce = true}) {
    final wasActive = state.hasActiveSleepTimer;
    _disarmSleepTimer();
    ref.read(playerProvider.notifier).setStopAtTrackEnd(false);
    state = state.copyWith(
      clearSleepTimerRemaining: true,
      sleepAfterCurrentTrack: false,
      statusMessage: announce && wasActive ? '已关闭定时' : null,
    );
  }

  /// Time is up: stop now, or after the song that is playing.
  Future<void> _onSleepDeadline() async {
    final player = ref.read(playerProvider);
    if (state.sleepFinishTrack &&
        player.isPlaying &&
        player.currentSong != null) {
      _disarmSleepTimer();
      ref.read(playerProvider.notifier).setStopAtTrackEnd(true);
      state = state.copyWith(
        clearSleepTimerRemaining: true,
        sleepAfterCurrentTrack: true,
      );
      return;
    }
    await _executeSleepTimerAction();
  }

  Future<void> _executeSleepTimerAction() async {
    _disarmSleepTimer();
    ref.read(playerProvider.notifier).setStopAtTrackEnd(false);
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
        await AndroidAudioService.instance.exitApp();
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

/// 25 → "25 分钟", 90 → "1 小时 30 分钟".
String formatSleepLength(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m 分钟';
  if (m == 0) return '$h 小时';
  return '$h 小时 $m 分钟';
}
