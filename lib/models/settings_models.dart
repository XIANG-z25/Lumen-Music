import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum AppThemePreference {
  system('system', '跟随系统'),
  light('light', '浅色'),
  dark('dark', '深色');

  final String id;
  final String label;
  const AppThemePreference(this.id, this.label);

  ThemeMode get toThemeMode => switch (this) {
        AppThemePreference.system => ThemeMode.system,
        AppThemePreference.light => ThemeMode.light,
        AppThemePreference.dark => ThemeMode.dark,
      };

  static AppThemePreference fromId(String? id) {
    return AppThemePreference.values.firstWhere(
      (e) => e.id == id,
      orElse: () => AppThemePreference.dark,
    );
  }
}

enum SleepTimerAction {
  pause('pause', '暂停播放'),
  exitApp('exit', '退出客户端');

  final String id;
  final String label;
  const SleepTimerAction(this.id, this.label);

  static SleepTimerAction fromId(String? id) {
    return SleepTimerAction.values.firstWhere(
      (e) => e.id == id,
      orElse: () => SleepTimerAction.pause,
    );
  }
}

enum CloseButtonBehavior {
  minimizeToTray('tray', '最小化到托盘'),
  exitApp('exit', '直接退出');

  final String id;
  final String label;
  const CloseButtonBehavior(this.id, this.label);

  static CloseButtonBehavior fromId(String? id) {
    return CloseButtonBehavior.values.firstWhere(
      (e) => e.id == id,
      orElse: () => CloseButtonBehavior.minimizeToTray,
    );
  }
}

enum DesktopLyricAlign {
  left('left', '居左'),
  center('center', '居中'),
  right('right', '居右');

  final String id;
  final String label;
  const DesktopLyricAlign(this.id, this.label);

  static DesktopLyricAlign fromId(String? id) {
    return DesktopLyricAlign.values.firstWhere(
      (e) => e.id == id,
      orElse: () => DesktopLyricAlign.center,
    );
  }
}

enum GlobalStatusLyricMode {
  subtitle('subtitle', '副标题显示歌词'),
  titlePriority('titlePriority', '标题优先歌词（适配灵动岛）');

  final String id;
  final String label;
  const GlobalStatusLyricMode(this.id, this.label);

  static GlobalStatusLyricMode fromId(String? id) {
    return GlobalStatusLyricMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => GlobalStatusLyricMode.subtitle,
    );
  }
}

/// How the app asks Android for the display refresh rate.
enum RefreshRateMode {
  smart('smart', '智能', '滑动时自动升到屏幕最高刷新率，静止后交还系统降频'),
  max('max', '最高', '应用在前台时始终请求屏幕最高刷新率，耗电更多'),
  standard('standard', '60Hz', '固定请求 60Hz，最省电');

  final String id;
  final String label;
  final String description;
  const RefreshRateMode(this.id, this.label, this.description);

  static RefreshRateMode fromId(String? id) {
    return RefreshRateMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => RefreshRateMode.smart,
    );
  }
}

class DesktopLyricsConfig {
  final bool enabled;
  final bool locked;
  final bool twoLineMode;
  final bool showTranslation;
  final bool karaokeHighlight;
  final double fontSize;
  final int fontWeight; // 400..800
  final String fontFamily;
  final int activeColorValue;
  final int inactiveColorValue;
  final int strokeColorValue;
  final double strokeWidth;
  final int backgroundColorValue;
  final double backgroundOpacity;
  final double cornerRadius;
  final DesktopLyricAlign textAlign;
  final double windowWidth;
  final double windowHeight;
  final double? windowX;
  final double? windowY;
  final int timeOffsetMs;

  const DesktopLyricsConfig({
    this.enabled = false,
    this.locked = false,
    this.twoLineMode = true,
    this.showTranslation = true,
    this.karaokeHighlight = true,
    this.fontSize = 26.0,
    this.fontWeight = 700,
    this.fontFamily = '',
    this.activeColorValue = 0xFFFA243C,
    this.inactiveColorValue = 0xFFF2F2F7,
    this.strokeColorValue = 0xE6000000,
    this.strokeWidth = 1.6,
    this.backgroundColorValue = 0xFF141418,
    this.backgroundOpacity = 0.42,
    this.cornerRadius = 14.0,
    this.textAlign = DesktopLyricAlign.center,
    this.windowWidth = 760.0,
    this.windowHeight = 114.0,
    this.windowX,
    this.windowY,
    this.timeOffsetMs = 0,
  });

  Color get activeColor => Color(activeColorValue);
  Color get inactiveColor => Color(inactiveColorValue);
  Color get strokeColor => Color(strokeColorValue);
  Color get backgroundColor => Color(backgroundColorValue);

  DesktopLyricsConfig copyWith({
    bool? enabled,
    bool? locked,
    bool? twoLineMode,
    bool? showTranslation,
    bool? karaokeHighlight,
    double? fontSize,
    int? fontWeight,
    String? fontFamily,
    int? activeColorValue,
    int? inactiveColorValue,
    int? strokeColorValue,
    double? strokeWidth,
    int? backgroundColorValue,
    double? backgroundOpacity,
    double? cornerRadius,
    DesktopLyricAlign? textAlign,
    double? windowWidth,
    double? windowHeight,
    double? windowX,
    double? windowY,
    bool clearPosition = false,
    int? timeOffsetMs,
  }) {
    return DesktopLyricsConfig(
      enabled: enabled ?? this.enabled,
      locked: locked ?? this.locked,
      twoLineMode: twoLineMode ?? this.twoLineMode,
      showTranslation: showTranslation ?? this.showTranslation,
      karaokeHighlight: karaokeHighlight ?? this.karaokeHighlight,
      fontSize: (fontSize ?? this.fontSize).clamp(14.0, 52.0),
      fontWeight: (fontWeight ?? this.fontWeight).clamp(400, 800),
      fontFamily: fontFamily ?? this.fontFamily,
      activeColorValue: activeColorValue ?? this.activeColorValue,
      inactiveColorValue: inactiveColorValue ?? this.inactiveColorValue,
      strokeColorValue: strokeColorValue ?? this.strokeColorValue,
      strokeWidth: (strokeWidth ?? this.strokeWidth).clamp(0.0, 4.5),
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      backgroundOpacity:
          (backgroundOpacity ?? this.backgroundOpacity).clamp(0.0, 0.92),
      cornerRadius: (cornerRadius ?? this.cornerRadius).clamp(0.0, 28.0),
      textAlign: textAlign ?? this.textAlign,
      windowWidth: (windowWidth ?? this.windowWidth).clamp(420.0, 1280.0),
      windowHeight: (windowHeight ?? this.windowHeight).clamp(72.0, 240.0),
      windowX: clearPosition ? null : (windowX ?? this.windowX),
      windowY: clearPosition ? null : (windowY ?? this.windowY),
      timeOffsetMs: (timeOffsetMs ?? this.timeOffsetMs).clamp(-5000, 5000),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'locked': locked,
        'twoLineMode': twoLineMode,
        'showTranslation': showTranslation,
        'karaokeHighlight': karaokeHighlight,
        'fontSize': fontSize,
        'fontWeight': fontWeight,
        'fontFamily': fontFamily,
        'activeColorValue': activeColorValue,
        'inactiveColorValue': inactiveColorValue,
        'strokeColorValue': strokeColorValue,
        'strokeWidth': strokeWidth,
        'backgroundColorValue': backgroundColorValue,
        'backgroundOpacity': backgroundOpacity,
        'cornerRadius': cornerRadius,
        'textAlign': textAlign.id,
        'windowWidth': windowWidth,
        'windowHeight': windowHeight,
        if (windowX != null) 'windowX': windowX,
        if (windowY != null) 'windowY': windowY,
        'timeOffsetMs': timeOffsetMs,
      };

  factory DesktopLyricsConfig.fromJson(Map<String, dynamic> json) {
    return DesktopLyricsConfig(
      enabled: json['enabled'] == true,
      locked: json['locked'] == true,
      twoLineMode: json['twoLineMode'] != false,
      showTranslation: json['showTranslation'] != false,
      karaokeHighlight: json['karaokeHighlight'] != false,
      fontSize: ((json['fontSize'] as num?)?.toDouble() ?? 26.0).clamp(14.0, 52.0),
      fontWeight: ((json['fontWeight'] as num?)?.toInt() ?? 700).clamp(400, 800),
      fontFamily: json['fontFamily']?.toString() ?? '',
      activeColorValue:
          (json['activeColorValue'] as num?)?.toInt() ?? 0xFFFA243C,
      inactiveColorValue:
          (json['inactiveColorValue'] as num?)?.toInt() ?? 0xFFF2F2F7,
      strokeColorValue:
          (json['strokeColorValue'] as num?)?.toInt() ?? 0xE6000000,
      strokeWidth:
          ((json['strokeWidth'] as num?)?.toDouble() ?? 1.6).clamp(0.0, 4.5),
      backgroundColorValue:
          (json['backgroundColorValue'] as num?)?.toInt() ?? 0xFF141418,
      backgroundOpacity:
          ((json['backgroundOpacity'] as num?)?.toDouble() ?? 0.42)
              .clamp(0.0, 0.92),
      cornerRadius:
          ((json['cornerRadius'] as num?)?.toDouble() ?? 14.0).clamp(0.0, 28.0),
      textAlign: DesktopLyricAlign.fromId(json['textAlign']?.toString()),
      windowWidth:
          ((json['windowWidth'] as num?)?.toDouble() ?? 760.0).clamp(420.0, 1280.0),
      windowHeight:
          ((json['windowHeight'] as num?)?.toDouble() ?? 114.0).clamp(72.0, 240.0),
      windowX: (json['windowX'] as num?)?.toDouble(),
      windowY: (json['windowY'] as num?)?.toDouble(),
      timeOffsetMs:
          ((json['timeOffsetMs'] as num?)?.toInt() ?? 0).clamp(-5000, 5000),
    );
  }
}

enum ShortcutAction {
  playPause('playPause', '播放 / 暂停'),
  previous('previous', '上一首'),
  next('next', '下一首'),
  volumeUp('volumeUp', '增大音量'),
  volumeDown('volumeDown', '减小音量'),
  toggleMute('toggleMute', '静音 / 取消静音'),
  toggleLyrics('toggleLyrics', '展开 / 收起全屏歌词'),
  toggleDesktopLyrics('toggleDesktopLyrics', '显示 / 隐藏桌面歌词'),
  toggleLike('toggleLike', '喜欢 / 取消喜欢');

  final String id;
  final String label;
  const ShortcutAction(this.id, this.label);
}

class ShortcutBinding {
  final bool ctrl;
  final bool alt;
  final bool shift;
  final int keyId;
  final int winVkCode;
  final String keyLabel;

  const ShortcutBinding({
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    required this.keyId,
    required this.winVkCode,
    required this.keyLabel,
  });

  String get displayText {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      keyLabel,
    ];
    return parts.join(' + ');
  }

  bool get hasModifier => ctrl || alt || shift;

  int get winModifiers {
    var mods = 0x4000; // MOD_NOREPEAT
    if (alt) mods |= 0x0001; // MOD_ALT
    if (ctrl) mods |= 0x0002; // MOD_CONTROL
    if (shift) mods |= 0x0004; // MOD_SHIFT
    return mods;
  }

  Map<String, dynamic> toJson() => {
        'ctrl': ctrl,
        'alt': alt,
        'shift': shift,
        'keyId': keyId,
        'winVkCode': winVkCode,
        'keyLabel': keyLabel,
      };

  factory ShortcutBinding.fromJson(Map<String, dynamic> json) {
    return ShortcutBinding(
      ctrl: json['ctrl'] == true,
      alt: json['alt'] == true,
      shift: json['shift'] == true,
      keyId: (json['keyId'] as num?)?.toInt() ?? 0,
      winVkCode: (json['winVkCode'] as num?)?.toInt() ?? 0,
      keyLabel: json['keyLabel']?.toString() ?? '',
    );
  }

  static Map<ShortcutAction, ShortcutBinding> defaultBindings() {
    return {
      ShortcutAction.playPause: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.space.keyId,
        winVkCode: 0x20,
        keyLabel: 'Space',
      ),
      ShortcutAction.previous: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.arrowLeft.keyId,
        winVkCode: 0x25,
        keyLabel: '←',
      ),
      ShortcutAction.next: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.arrowRight.keyId,
        winVkCode: 0x27,
        keyLabel: '→',
      ),
      ShortcutAction.volumeUp: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.arrowUp.keyId,
        winVkCode: 0x26,
        keyLabel: '↑',
      ),
      ShortcutAction.volumeDown: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.arrowDown.keyId,
        winVkCode: 0x28,
        keyLabel: '↓',
      ),
      ShortcutAction.toggleMute: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.keyM.keyId,
        winVkCode: 0x4D,
        keyLabel: 'M',
      ),
      ShortcutAction.toggleLyrics: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.keyL.keyId,
        winVkCode: 0x4C,
        keyLabel: 'L',
      ),
      ShortcutAction.toggleDesktopLyrics: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.keyG.keyId,
        winVkCode: 0x47,
        keyLabel: 'G',
      ),
      ShortcutAction.toggleLike: ShortcutBinding(
        ctrl: true,
        alt: true,
        keyId: LogicalKeyboardKey.keyD.keyId,
        winVkCode: 0x44,
        keyLabel: 'D',
      ),
    };
  }

  /// Maps a Flutter [LogicalKeyboardKey] to a Win32 Virtual-Key code and label.
  static ({int vk, String label})? mapLogicalKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return (vk: 0x20, label: 'Space');
    if (key == LogicalKeyboardKey.arrowLeft) return (vk: 0x25, label: '←');
    if (key == LogicalKeyboardKey.arrowUp) return (vk: 0x26, label: '↑');
    if (key == LogicalKeyboardKey.arrowRight) return (vk: 0x27, label: '→');
    if (key == LogicalKeyboardKey.arrowDown) return (vk: 0x28, label: '↓');
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      return (vk: 0x0D, label: 'Enter');
    }

    // A-Z
    final id = key.keyId;
    if (id >= LogicalKeyboardKey.keyA.keyId &&
        id <= LogicalKeyboardKey.keyZ.keyId) {
      final offset = id - LogicalKeyboardKey.keyA.keyId;
      final ch = String.fromCharCode(65 + offset);
      return (vk: 0x41 + offset, label: ch);
    }

    // 0-9
    if (id >= LogicalKeyboardKey.digit0.keyId &&
        id <= LogicalKeyboardKey.digit9.keyId) {
      final offset = id - LogicalKeyboardKey.digit0.keyId;
      return (vk: 0x30 + offset, label: '$offset');
    }

    // F1-F12
    if (id >= LogicalKeyboardKey.f1.keyId && id <= LogicalKeyboardKey.f12.keyId) {
      final offset = id - LogicalKeyboardKey.f1.keyId;
      return (vk: 0x70 + offset, label: 'F${offset + 1}');
    }

    // Media keys
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      return (vk: 0xB3, label: 'MediaPlay');
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      return (vk: 0xB0, label: 'MediaNext');
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      return (vk: 0xB1, label: 'MediaPrev');
    }
    if (key == LogicalKeyboardKey.comma) return (vk: 0xBC, label: ',');
    if (key == LogicalKeyboardKey.period) return (vk: 0xBE, label: '.');
    if (key == LogicalKeyboardKey.slash) return (vk: 0xBF, label: '/');
    if (key == LogicalKeyboardKey.minus) return (vk: 0xBD, label: '-');
    if (key == LogicalKeyboardKey.equal) return (vk: 0xBB, label: '=');

    return null;
  }

  @override
  bool operator ==(Object other) {
    return other is ShortcutBinding &&
        other.ctrl == ctrl &&
        other.alt == alt &&
        other.shift == shift &&
        other.keyId == keyId;
  }

  @override
  int get hashCode => Object.hash(ctrl, alt, shift, keyId);
}

class AccentPreset {
  final String name;
  final Color color;

  const AccentPreset(this.name, this.color);

  static const List<AccentPreset> presets = [
    AccentPreset('珊瑚', Color(0xFFF8566C)),
    AccentPreset('樱粉', Color(0xFFEF7AA6)),
    AccentPreset('暮紫', Color(0xFF9479F2)),
    AccentPreset('晴蓝', Color(0xFF4B8DF8)),
    AccentPreset('湖青', Color(0xFF27AFB8)),
    AccentPreset('松石', Color(0xFF35B586)),
    AccentPreset('蜜橘', Color(0xFFF2854A)),
    AccentPreset('香槟', Color(0xFFC79A55)),
    AccentPreset('鸭梨红', Color(0xFFFA243C)),
  ];
}
