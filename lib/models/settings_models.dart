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

enum ShortcutAction {
  playPause('playPause', '播放 / 暂停'),
  previous('previous', '上一首'),
  next('next', '下一首'),
  volumeUp('volumeUp', '增大音量'),
  volumeDown('volumeDown', '减小音量'),
  toggleMute('toggleMute', '静音 / 取消静音'),
  toggleLyrics('toggleLyrics', '展开 / 收起歌词'),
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
    AccentPreset('鸭梨红', Color(0xFFFA243C)),
    AccentPreset('冈易红', Color(0xFFE60026)),
    AccentPreset('海湾蓝', Color(0xFF0A84FF)),
    AccentPreset('薄荷绿', Color(0xFF30D158)),
    AccentPreset('琥珀橙', Color(0xFFFF9F0A)),
    AccentPreset('丁香紫', Color(0xFFBF5AF2)),
    AccentPreset('樱花粉', Color(0xFFFF6482)),
    AccentPreset('青碧蓝', Color(0xFF5AC8FA)),
  ];
}
