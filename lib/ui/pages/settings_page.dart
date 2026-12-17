import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/system/android_system_service.dart';
import '../../core/system/windows_system_service.dart';
import '../../models/music_models.dart';
import '../../models/settings_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/album_art.dart';
import '../widgets/desktop_lyrics_customizer.dart';
import '../widgets/page_back_button.dart';
import '../widgets/platform_badge.dart';
import '../widgets/taste_sheet.dart';
import 'login_dialog.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  static const String _githubUrl = 'https://github.com/XIANG-z25/Lumen-Music';
  static const String _appVersion = 'v1.5.0';

  final TextEditingController _hexColorController = TextEditingController();
  ShortcutAction? _recordingAction;
  final FocusNode _recorderFocusNode = FocusNode();

  Future<void> _copyGitHubUrl() async {
    await Clipboard.setData(const ClipboardData(text: _githubUrl));
    if (mounted) {
      showAppToast(context, '已复制 GitHub 开源地址');
    }
  }

  Future<void> _openGitHubUrl() async {
    var opened = false;
    if (Platform.isWindows) {
      opened = await WindowsSystemService.openUrl(_githubUrl);
    } else if (Platform.isAndroid) {
      opened = await AndroidSystemService.openUrl(_githubUrl);
    }
    if (!opened) {
      await _copyGitHubUrl();
    }
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(settingsProvider.notifier).refreshCacheStats();
    });
  }

  @override
  void dispose() {
    _hexColorController.dispose();
    _recorderFocusNode.dispose();
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    return '${(mb / 1024).toStringAsFixed(2)} GB';
  }

  void _startRecording(ShortcutAction action) {
    setState(() => _recordingAction = action);
    _recorderFocusNode.requestFocus();
  }

  KeyEventResult _handleRecorderKeyEvent(FocusNode node, KeyEvent event) {
    if (_recordingAction == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _recordingAction = null);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight) {
      return KeyEventResult.handled;
    }

    final mapped = ShortcutBinding.mapLogicalKey(key);
    if (mapped == null) {
      return KeyEventResult.handled;
    }

    final keyboard = HardwareKeyboard.instance;
    final binding = ShortcutBinding(
      ctrl: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
      keyId: key.keyId,
      winVkCode: mapped.vk,
      keyLabel: mapped.label,
    );

    final action = _recordingAction!;
    setState(() => _recordingAction = null);
    ref.read(settingsProvider.notifier).updateShortcut(action, binding);
    return KeyEventResult.handled;
  }

  void _openCustomColorDialog(Color currentColor) {
    final hsv = HSVColor.fromColor(currentColor);
    var hue = hsv.hue;
    var sat = hsv.saturation.clamp(0.35, 1.0);
    var val = hsv.value.clamp(0.45, 1.0);
    _hexColorController.text =
        '#${currentColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final p = ctx.palette;
            final preview = HSVColor.fromAHSV(1.0, hue, sat, val).toColor();
            return AlertDialog(
              backgroundColor: ThemePalette.ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              ),
              title: const Text(
                '自定义主题强调色',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              content: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 48,
                      decoration: BoxDecoration(
                        color: preview,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.45),
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '#${preview.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _ColorSliderRow(
                      label: '色相',
                      labelColor: Colors.white,
                      value: hue / 360.0,
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFFF0000),
                          Color(0xFFFFFF00),
                          Color(0xFF00FF00),
                          Color(0xFF00FFFF),
                          Color(0xFF0000FF),
                          Color(0xFFFF00FF),
                          Color(0xFFFF0000),
                        ],
                      ),
                      onChanged: (v) {
                        setDialogState(() {
                          hue = v * 360.0;
                          final c =
                              HSVColor.fromAHSV(1.0, hue, sat, val).toColor();
                          _hexColorController.text =
                              '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    _ColorSliderRow(
                      label: '饱和度',
                      labelColor: Colors.white,
                      value: sat,
                      gradient: LinearGradient(
                        colors: [
                          HSVColor.fromAHSV(1.0, hue, 0.2, val).toColor(),
                          HSVColor.fromAHSV(1.0, hue, 1.0, val).toColor(),
                        ],
                      ),
                      onChanged: (v) =>
                          setDialogState(() => sat = v.clamp(0.2, 1.0)),
                    ),
                    const SizedBox(height: 10),
                    _ColorSliderRow(
                      label: '亮度',
                      labelColor: Colors.white,
                      value: val,
                      gradient: LinearGradient(
                        colors: [
                          HSVColor.fromAHSV(1.0, hue, sat, 0.35).toColor(),
                          HSVColor.fromAHSV(1.0, hue, sat, 1.0).toColor(),
                        ],
                      ),
                      onChanged: (v) =>
                          setDialogState(() => val = v.clamp(0.35, 1.0)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _hexColorController,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Hex 色值 (如 #FA243C)',
                        labelStyle: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.24),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: Colors.white.withValues(alpha: 0.3),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Colors.white),
                        ),
                      ),
                      onChanged: (text) {
                        final cleaned = text.trim().replaceAll('#', '');
                        if (cleaned.length == 6) {
                          final parsed = int.tryParse('FF$cleaned', radix: 16);
                          if (parsed != null) {
                            final h = HSVColor.fromColor(Color(parsed));
                            setDialogState(() {
                              hue = h.hue;
                              sat = h.saturation;
                              val = h.value;
                            });
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    '取消',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () {
                    ref
                        .read(settingsProvider.notifier)
                        .setAccentColor(preview);
                    Navigator.of(ctx).pop();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text(
                    '应用颜色',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform =
        ref.watch(settingsProvider.select((s) => s.activePlatform));
    final themePreference =
        ref.watch(settingsProvider.select((s) => s.themePreference));
    final accentColorValue =
        ref.watch(settingsProvider.select((s) => s.accentColorValue));
    final showLyricTranslation =
        ref.watch(settingsProvider.select((s) => s.showLyricTranslation));
    final lyricFontScale =
        ref.watch(settingsProvider.select((s) => s.lyricFontScale));
    final enableShortcuts =
        ref.watch(settingsProvider.select((s) => s.enableShortcuts));
    final enableGlobalHotkeys =
        ref.watch(settingsProvider.select((s) => s.enableGlobalHotkeys));
    final globalHotkeyConflicts =
        ref.watch(settingsProvider.select((s) => s.globalHotkeyConflicts));
    final shortcuts = ref.watch(settingsProvider.select((s) => s.shortcuts));
    final launchAtStartup =
        ref.watch(settingsProvider.select((s) => s.launchAtStartup));
    final closeButtonBehavior =
        ref.watch(settingsProvider.select((s) => s.closeButtonBehavior));
    final cacheSizeBytes =
        ref.watch(settingsProvider.select((s) => s.cacheSizeBytes));
    final cacheFileCount =
        ref.watch(settingsProvider.select((s) => s.cacheFileCount));
    final androidLowPowerBlur =
        ref.watch(settingsProvider.select((s) => s.androidLowPowerBlur));
    final audioCacheMaxBytes =
        ref.watch(settingsProvider.select((s) => s.audioCacheMaxBytes));

    final preferredQuality =
        ref.watch(playerProvider.select((s) => s.preferredQuality));
    final auth = ref.watch(authProvider);
    final canGoBack =
        ref.watch(navigationProvider.select((n) => n.canGoBack));

    ref.listen<String?>(
      settingsProvider.select((s) => s.statusMessage),
      (prev, next) {
        if (next != null && next != prev) {
          showAppToast(context, next);
          ref.read(settingsProvider.notifier).clearStatusMessage();
        }
      },
    );

    final sections = <Widget>[
      const PageBackButton(),
      const SizedBox(height: 4),
      Text(
        '个性化设置',
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          color: p.textPrimary,
        ),
      ),
      const SizedBox(height: 8),
      Divider(color: p.outline, height: 1),
      const SizedBox(height: 16),

      // 1. Account & Multi-Platform Mode
      _SettingsSection(
        title: '多平台账号与聚合模式',
        children: [
          _SettingsToggleRow(
            title: '聚合模式',
            subtitle: aggregationMode
                ? '已开启：推荐、榜单、搜索、资料库、最近播放与待播清单展示全部平台'
                : '已关闭（默认）：仅显示当前选定的登录平台',
            value: aggregationMode,
            onChanged: ref.read(settingsProvider.notifier).setAggregationMode,
          ),
          if (!aggregationMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final plat in MusicPlatform.values)
                    ChoiceChip(
                      label: Text('${plat.code} ${plat.label}'),
                      selected: activePlatform == plat,
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: activePlatform == plat
                            ? Colors.white
                            : p.textPrimary,
                      ),
                      onSelected: (_) => ref
                          .read(settingsProvider.notifier)
                          .setActivePlatform(plat),
                    ),
                ],
              ),
            ),
          Divider(color: p.divider, height: 1),
          for (final plat in MusicPlatform.values) ...[
            Builder(
              builder: (_) {
                final session = auth.sessionFor(plat);
                final loggedIn = session != null;
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      if (loggedIn && session.user.avatarUrl.isNotEmpty)
                        CircleAvatar(
                          radius: 19,
                          backgroundColor: p.surfaceElevated,
                          backgroundImage: NeteaseNetworkImage(
                            session.user.avatarUrl,
                            decodePx: 120,
                          ),
                        )
                      else
                        CircleAvatar(
                          radius: 19,
                          backgroundColor: p.surfaceElevated,
                          child: PlatformBadge(platform: plat),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                PlatformBadge(platform: plat, compact: true),
                                const SizedBox(width: 6),
                                Text(
                                  plat.label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              loggedIn
                                  ? '${session.user.nickname} · ${session.playlists.length} 个歌单 · ${session.likedSongKeys.length ~/ 2} 首喜欢'
                                  : '未登录账号',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (loggedIn)
                        OutlinedButton(
                          onPressed: () =>
                              ref.read(authProvider.notifier).logout(plat),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: p.divider),
                            foregroundColor: p.accent,
                          ),
                          child: const Text('退出'),
                        )
                      else
                        FilledButton(
                          onPressed: () => showDialog<bool>(
                            context: context,
                            builder: (_) => LoginDialog(initialPlatform: plat),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Color(plat.colorValue),
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('登录'),
                        ),
                    ],
                  ),
                );
              },
            ),
            if (plat != MusicPlatform.values.last)
              Divider(color: p.divider, height: 1, indent: 64),
          ],
        ],
      ),

      const SizedBox(height: 22),

      // Recommendations & notification
      _SettingsSection(
        title: Platform.isAndroid ? '推荐与通知' : '推荐',
        children: [
          const _TasteRow(),
          if (Platform.isAndroid) ...[
            Divider(color: p.divider, height: 1),
            const _NotificationControlsRows(),
          ],
        ],
      ),
      const SizedBox(height: 22),

      // 2. Appearance & Theme
      _SettingsSection(
        title: '外观与主题',
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '黑白主题模式',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final mode in AppThemePreference.values) ...[
                      Expanded(
                        child: _ThemeModeCard(
                          preference: mode,
                          selected: themePreference == mode,
                          onTap: () => ref
                              .read(settingsProvider.notifier)
                              .setThemePreference(mode),
                        ),
                      ),
                      if (mode != AppThemePreference.values.last)
                        const SizedBox(width: 12),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Divider(color: p.divider, height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '主题强调色',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () =>
                          _openCustomColorDialog(Color(accentColorValue)),
                      icon: Icon(
                        CupertinoIcons.eyedropper,
                        size: 14,
                        color: p.accent,
                      ),
                      label: Text(
                        '自定义颜色',
                        style: TextStyle(fontSize: 12.5, color: p.accent),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    for (final preset in AccentPreset.presets)
                      _ColorSwatchItem(
                        name: preset.name,
                        color: preset.color,
                        selected: accentColorValue == preset.color.toARGB32(),
                        onTap: () => ref
                            .read(settingsProvider.notifier)
                            .setAccentColor(preset.color),
                      ),
                    if (!AccentPreset.presets.any(
                      (e) => e.color.toARGB32() == accentColorValue,
                    ))
                      _ColorSwatchItem(
                        name: '自定义',
                        color: Color(accentColorValue),
                        selected: true,
                        onTap: () =>
                            _openCustomColorDialog(Color(accentColorValue)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Divider(color: p.divider, height: 1),
          if (isMobileUi(context)) ...[
            _SettingsToggleRow(
              title: '黑胶唱片播放页',
              subtitle: '播放时封面像唱片一样转动，会多用一点电',
              value:
                  ref.watch(settingsProvider.select((s) => s.vinylPlayer)),
              onChanged: ref.read(settingsProvider.notifier).setVinylPlayer,
            ),
            Divider(color: p.divider, height: 1),
            _SettingsToggleRow(
              title: '底部播放条显示歌词',
              subtitle: '在歌名下方滚动显示当前这一句；关闭后只显示歌名和歌手',
              value: ref.watch(
                settingsProvider.select((s) => s.miniPlayerLyrics),
              ),
              onChanged:
                  ref.read(settingsProvider.notifier).setMiniPlayerLyrics,
            ),
            Divider(color: p.divider, height: 1),
          ],
          _SettingsToggleRow(
            title: '全屏歌词显示双语翻译',
            subtitle: '外文歌曲自动在原词下方显示中文译文',
            value: showLyricTranslation,
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setShowLyricTranslation(v),
          ),
          Divider(color: p.divider, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '全屏歌词字号',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '调整歌词视图中的滚动字体大小',
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
                CupertinoSlidingSegmentedControl<double>(
                  groupValue: lyricFontScale,
                  backgroundColor: p.windowBg,
                  thumbColor: p.surfaceElevated,
                  children: {
                    0.85: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        '紧凑',
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                    1.0: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        '标准',
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                    1.2: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        '超大',
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                  },
                    onValueChanged: (v) {
                    if (v != null) {
                      ref.read(settingsProvider.notifier).setLyricFontScale(v);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),

      const SizedBox(height: 22),

      // 3. Desktop & Global Lyrics
      const _SettingsSection(
        title: '桌面歌词与全局歌词',
        children: [
          DesktopAndGlobalLyricsPanel(),
        ],
      ),

      const SizedBox(height: 22),

      // 4. Playback & Quality
      _SettingsSection(
        title: '播放与音质',
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '偏好最高音质（无更高音质时自动向下兼容）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final q in AudioQuality.values.reversed)
                      ChoiceChip(
                        label: Text('${q.label} (${q.subtitle})'),
                        selected: preferredQuality == q,
                        selectedColor: p.accent.withValues(alpha: 0.2),
                        checkmarkColor: p.accent,
                        backgroundColor: p.windowBg,
                        side: BorderSide(
                          color: preferredQuality == q ? p.accent : p.divider,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          color:
                              preferredQuality == q ? p.accent : p.textPrimary,
                        ),
                        onSelected: (_) => ref
                            .read(playerProvider.notifier)
                            .setPreferredQuality(q),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),

      const SizedBox(height: 22),

      // 4. Isolated Sleep Timer Section (prevents 1s countdown from rebuilding other sections)
      const _SleepTimerSection(),

      const SizedBox(height: 22),

      // 5. Keyboard Shortcuts (desktop only)
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) ...[
        _SettingsSection(
          title: '快捷键设置',
          trailing: TextButton(
            onPressed: () =>
                ref.read(settingsProvider.notifier).resetDefaultShortcuts(),
            child: Text(
              '恢复默认',
              style: TextStyle(fontSize: 12.5, color: p.accent),
            ),
          ),
          children: [
            _SettingsToggleRow(
              title: '启用快捷键',
              subtitle: '开启或关闭全部应用内及全局播放控制快捷键',
              value: enableShortcuts,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setShortcutsEnabled(v),
            ),
            if (Platform.isWindows) ...[
              Divider(color: p.divider, height: 1),
              _SettingsToggleRow(
                title: '启用全局系统快捷键',
                subtitle: '窗口最小化或在其他软件中工作时依然响应组合键（建议包含 Ctrl / Alt）',
                value: enableGlobalHotkeys,
                enabled: enableShortcuts,
                onChanged: (v) =>
                    ref.read(settingsProvider.notifier).setGlobalHotkeysEnabled(v),
              ),
            ],
            if (enableShortcuts &&
                enableGlobalHotkeys &&
                globalHotkeyConflicts.isNotEmpty) ...[
              Divider(color: p.divider, height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.exclamationmark_triangle_fill,
                      size: 15,
                      color: p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '部分全局快捷键已被系统或其他软件占用（${globalHotkeyConflicts.map((e) => e.label).join("、")}），应用内仍可正常使用或点击下方重新录制组合键。',
                        style: TextStyle(fontSize: 12, color: p.accent),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Divider(color: p.divider, height: 1),
            for (final action in ShortcutAction.values) ...[
              _ShortcutBindingRow(
                action: action,
                binding: shortcuts[action],
                enabled: enableShortcuts,
                isRecording: _recordingAction == action,
                hasConflict: globalHotkeyConflicts.contains(action),
                onTapRecord: () => _startRecording(action),
                onClear: () =>
                    ref.read(settingsProvider.notifier).clearShortcut(action),
              ),
              if (action != ShortcutAction.values.last)
                Divider(color: p.divider, height: 1),
            ],
          ],
        ),
        const SizedBox(height: 22),
      ],

      // 6. System & Cache
      _SettingsSection(
        title: '系统与存储',
        children: [
          if (Platform.isWindows) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '点击关闭按钮 (×) 时',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '选择隐藏到右下角系统托盘继续听歌，或直接退出软件',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  CupertinoSlidingSegmentedControl<CloseButtonBehavior>(
                    groupValue: closeButtonBehavior,
                    backgroundColor: p.windowBg,
                    thumbColor: p.surfaceElevated,
                    children: {
                      for (final b in CloseButtonBehavior.values)
                        b: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Text(
                            b.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                    },
                    onValueChanged: (v) {
                      if (v != null) {
                        ref
                            .read(settingsProvider.notifier)
                            .setCloseButtonBehavior(v);
                      }
                    },
                  ),
                ],
              ),
            ),
            Divider(color: p.divider, height: 1),
            _SettingsToggleRow(
              title: '开机自动运行',
              subtitle: '登录 Windows 桌面时自动启动本客户端',
              value: launchAtStartup,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setLaunchAtStartup(v),
            ),
            Divider(color: p.divider, height: 1),
          ],
          if (Platform.isAndroid) ...[
            _SettingsToggleRow(
              title: '省电磨砂模式',
              subtitle: '禁用导航与播放器实时高斯模糊；系统省电模式下也会自动降级',
              value: androidLowPowerBlur,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setAndroidLowPowerBlur(v),
            ),
            Divider(color: p.divider, height: 1),
            const _RefreshRateRow(),
            Divider(color: p.divider, height: 1),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '歌曲音频缓存',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        audioCacheMaxBytes <= 0
                            ? '已占用 ${_formatBytes(cacheSizeBytes)} · 无上限 · $cacheFileCount 个音频文件'
                            : '已占用 ${_formatBytes(cacheSizeBytes)} / 上限 ${_formatBytes(audioCacheMaxBytes)} (LRU) · $cacheFileCount 个文件',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: cacheFileCount == 0
                      ? null
                      : () =>
                          ref.read(settingsProvider.notifier).clearAudioCache(),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: p.divider),
                    foregroundColor: p.textPrimary,
                  ),
                  child: const Text('清理缓存'),
                ),
              ],
            ),
          ),
          Divider(color: p.divider, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '歌曲缓存上限',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '超过上限时按最近使用顺序自动清理旧缓存',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in const [
                      (label: '500 MB', bytes: 500 * 1024 * 1024),
                      (label: '1 GB', bytes: 1024 * 1024 * 1024),
                      (label: '2 GB', bytes: 2 * 1024 * 1024 * 1024),
                      (label: '5 GB', bytes: 5 * 1024 * 1024 * 1024),
                      (label: '10 GB', bytes: 10 * 1024 * 1024 * 1024),
                      (label: '不限制', bytes: 0),
                    ])
                      GestureDetector(
                        onTap: () => ref
                            .read(settingsProvider.notifier)
                            .setAudioCacheMaxBytes(opt.bytes),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: audioCacheMaxBytes == opt.bytes
                                ? p.accent
                                : p.windowBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: audioCacheMaxBytes == opt.bytes
                                  ? p.accent
                                  : p.divider,
                            ),
                          ),
                          child: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: audioCacheMaxBytes == opt.bytes
                                  ? Colors.white
                                  : p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),

      const SizedBox(height: 22),

      // 7. About & Open Source
      _SettingsSection(
        title: '关于与开源',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Icon(
                      CupertinoIcons.music_note_2,
                      size: 32,
                      color: p.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lumen Music $_appVersion',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '第三方音乐客户端 · 基于 lbh66600/Lumen-Music · MIT License',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: p.divider, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GitHub 开源仓库',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: _openGitHubUrl,
                        child: Text(
                          _githubUrl,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: p.accent,
                            decoration: TextDecoration.underline,
                            decorationColor: p.accent,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _copyGitHubUrl,
                          icon: const Icon(
                            CupertinoIcons.doc_on_doc,
                            size: 13,
                          ),
                          label: const Text('复制'),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: p.divider),
                            foregroundColor: p.textPrimary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _openGitHubUrl,
                          icon: const Icon(
                            CupertinoIcons.arrow_up_right_square,
                            size: 13,
                          ),
                          label: const Text('访问'),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),

      const SizedBox(height: 22),

      // 8. Disclaimer (bottom of Settings)
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.surfaceCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  CupertinoIcons.info_circle,
                  size: 16,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 7),
                Text(
                  '免责声明',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Lumen Music 为第三方开源音乐客户端，仅用于个人技术学习、跨平台界面设计探索与音频播放架构研究，作者不懂任何编程语言，全部代码由 AI 构建。本软件不提供、不托管亦不分发任何受版权保护的音频文件，与网易云音乐、QQ 音乐、酷狗音乐等各平台官方无任何关联；所有在线曲库、歌单、歌词及云盘内容均由用户自行登录账号后从官方接口实时获取。请尊重音乐创作者及版权方权益，勿将本软件用于任何商业或侵权用途，下载及使用产生的相关风险由使用者自行承担。',
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    ];

    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);

    return Focus(
      focusNode: _recorderFocusNode,
      onKeyEvent: _handleRecorderKeyEvent,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          hPad,
          canGoBack ? 10 : (isMobile ? 16 : 20),
          hPad,
          isMobile ? kMobileBarsExtent : 56,
        ),
        physics: const ClampingScrollPhysics(),
        itemCount: sections.length,
        itemBuilder: (context, index) => sections[index],
      ),
    );
  }
}

class _SleepTimerSection extends ConsumerStatefulWidget {
  const _SleepTimerSection();

  @override
  ConsumerState<_SleepTimerSection> createState() => _SleepTimerSectionState();
}

class _SleepTimerSectionState extends ConsumerState<_SleepTimerSection> {
  final TextEditingController _sleepMinutesController =
      TextEditingController(text: '20');

  @override
  void dispose() {
    _sleepMinutesController.dispose();
    super.dispose();
  }

  String _formatCountdown(Duration d) {
    final hours = d.inHours;
    final mins = (d.inMinutes % 60).toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mins:$secs';
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final remaining =
        ref.watch(settingsProvider.select((s) => s.sleepTimerRemaining));
    final afterTrack =
        ref.watch(settingsProvider.select((s) => s.sleepAfterCurrentTrack));
    final action =
        ref.watch(settingsProvider.select((s) => s.sleepTimerAction));
    final hasActive = remaining != null || afterTrack;

    return _SettingsSection(
      title: '定时关闭',
      trailing: hasActive
          ? TextButton(
              onPressed: () =>
                  ref.read(settingsProvider.notifier).cancelSleepTimer(),
              child: Text(
                afterTrack
                    ? '本曲播完后${action.label}（点击取消）'
                    : '剩余 ${_formatCountdown(remaining!)}（点击取消）',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.accent,
                ),
              ),
            )
          : null,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _TimerChip(
                    label: '关闭',
                    selected: !hasActive,
                    onTap: () =>
                        ref.read(settingsProvider.notifier).cancelSleepTimer(),
                  ),
                  for (final mins in [15, 30, 45, 60, 90])
                    _TimerChip(
                      label: '$mins 分钟',
                      selected: remaining != null &&
                          (remaining.inMinutes - mins).abs() <= 1 &&
                          remaining.inSeconds <= mins * 60,
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .startSleepTimer(Duration(minutes: mins)),
                    ),
                  _TimerChip(
                    label: '播完当前歌曲',
                    selected: afterTrack,
                    onTap: () => ref
                        .read(settingsProvider.notifier)
                        .setSleepAfterCurrentTrack(true),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 12,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '自定义时长：',
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                      SizedBox(
                        width: 68,
                        height: 34,
                        child: TextField(
                          controller: _sleepMinutesController,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: p.textPrimary),
                          decoration: InputDecoration(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            filled: true,
                            fillColor: p.inputBg,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: p.divider),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '分钟',
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: () {
                          final mins = int.tryParse(
                                _sleepMinutesController.text.trim(),
                              ) ??
                              0;
                          if (mins > 0 && mins <= 720) {
                            ref
                                .read(settingsProvider.notifier)
                                .startSleepTimer(Duration(minutes: mins));
                          }
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: p.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        child: const Text('开始计时', style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '到期动作：',
                        style: TextStyle(fontSize: 13, color: p.textSecondary),
                      ),
                      const SizedBox(width: 6),
                      CupertinoSlidingSegmentedControl<SleepTimerAction>(
                        groupValue: action,
                        backgroundColor: p.windowBg,
                        thumbColor: p.surfaceElevated,
                        children: {
                          for (final act in SleepTimerAction.values)
                            act: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                act.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                        },
                        onValueChanged: (v) {
                          if (v != null) {
                            ref
                                .read(settingsProvider.notifier)
                                .setSleepTimerAction(v);
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  const _SettingsSection({
    required this.title,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          Material(
            color: p.surfaceCard,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: p.outline),
            ),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _SettingsToggleRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _SettingsToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: enabled ? p.textPrimary : p.textTertiary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: enabled ? p.textSecondary : p.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: p.accent,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}

class _ThemeModeCard extends StatelessWidget {
  final AppThemePreference preference;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeModeCard({
    required this.preference,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = switch (preference) {
      AppThemePreference.system => CupertinoIcons.device_desktop,
      AppThemePreference.light => CupertinoIcons.sun_max_fill,
      AppThemePreference.dark => CupertinoIcons.moon_fill,
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? p.accent.withValues(alpha: 0.14) : p.windowBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? p.accent : p.outline,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? p.accent : p.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  preference.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? p.accent : p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorSwatchItem extends StatelessWidget {
  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorSwatchItem({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? p.textPrimary : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: selected
                  ? const Icon(
                      CupertinoIcons.checkmark_alt,
                      color: Colors.white,
                      size: 16,
                    )
                  : null,
            ),
            const SizedBox(height: 5),
            Text(
              name,
              style: TextStyle(
                fontSize: 11,
                color: selected ? p.textPrimary : p.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorSliderRow extends StatelessWidget {
  final String label;
  final Color? labelColor;
  final double value;
  final Gradient gradient;
  final ValueChanged<double> onChanged;

  const _ColorSliderRow({
    required this.label,
    this.labelColor,
    required this.value,
    required this.gradient,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: labelColor ?? p.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 10,
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 10,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(value: value.clamp(0.0, 1.0), onChanged: onChanged),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TasteRow extends ConsumerWidget {
  const _TasteRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (tastes, muted) = ref.watch(
      settingsProvider.select((s) => (s.tastes, s.mutedArtists.length)),
    );
    return _SettingsLinkRow(
      title: '推荐口味',
      subtitle: [
        tastes.map((t) => t.label).join('、'),
        if (muted > 0) '已屏蔽 $muted 位歌手',
      ].join(' · '),
      onTap: () => showTasteSheet(context),
    );
  }
}

/// Whether the notification shade shows a player next to the system's own one.
class _NotificationControlsRows extends ConsumerWidget {
  const _NotificationControlsRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final enabled =
        ref.watch(settingsProvider.select((s) => s.notificationControls));
    return Column(
      children: [
        _SettingsToggleRow(
          title: '通知栏播放控件',
          subtitle: enabled
              ? '通知栏和锁屏显示封面、歌词和播放按钮'
              : '已关闭，通知栏只留一行提示。原子随身听、耳机和蓝牙按键照常可用',
          value: enabled,
          onChanged:
              ref.read(settingsProvider.notifier).setNotificationControls,
        ),
        if (!enabled)
          _SettingsLinkRow(
            title: '连剩下的一行也隐藏',
            subtitle: 'Android 要求后台播放保留一条通知；在系统设置里关掉「后台播放提示」即可，不影响播放',
            onTap: () async {
              final opened = await AndroidAudioService.instance
                  .openQuietNotificationSettings();
              if (!opened && context.mounted) {
                showAppToast(context, '请在系统设置的「通知」里找到本应用');
              }
            },
            color: p.accent,
          ),
      ],
    );
  }
}

class _SettingsLinkRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color? color;
  final VoidCallback onTap;

  const _SettingsLinkRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: color ?? p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: p.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _RefreshRateRow extends ConsumerStatefulWidget {
  const _RefreshRateRow();

  @override
  ConsumerState<_RefreshRateRow> createState() => _RefreshRateRowState();
}

class _RefreshRateRowState extends ConsumerState<_RefreshRateRow> {
  final Future<double?> _maxRate =
      AndroidAudioService.instance.maxRefreshRate();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final mode = ref.watch(settingsProvider.select((s) => s.refreshRateMode));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<double?>(
            future: _maxRate,
            builder: (context, snapshot) {
              final hz = snapshot.data;
              return Text(
                hz == null ? '屏幕刷新率' : '屏幕刷新率（本机最高 ${hz.round()}Hz）',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              );
            },
          ),
          const SizedBox(height: 3),
          Text(
            mode.description,
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final option in RefreshRateMode.values)
                _TimerChip(
                  label: option.label,
                  selected: option == mode,
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .setRefreshRateMode(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimerChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TimerChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: p.accent.withValues(alpha: 0.2),
      checkmarkColor: p.accent,
      backgroundColor: p.windowBg,
      side: BorderSide(color: selected ? p.accent : p.outline),
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: selected ? p.accent : p.textPrimary,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _ShortcutBindingRow extends StatelessWidget {
  final ShortcutAction action;
  final ShortcutBinding? binding;
  final bool enabled;
  final bool isRecording;
  final bool hasConflict;
  final VoidCallback onTapRecord;
  final VoidCallback onClear;

  const _ShortcutBindingRow({
    required this.action,
    required this.binding,
    required this.enabled,
    required this.isRecording,
    required this.hasConflict,
    required this.onTapRecord,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              action.label,
              style: TextStyle(
                fontSize: 13.5,
                color: enabled ? p.textPrimary : p.textTertiary,
              ),
            ),
          ),
          if (hasConflict)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: '全局热键被占用，点击右侧重新录制组合键',
                child: Icon(
                  CupertinoIcons.exclamationmark_circle,
                  size: 15,
                  color: p.accent,
                ),
              ),
            ),
          MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: GestureDetector(
              onTap: enabled ? onTapRecord : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isRecording
                      ? p.accent.withValues(alpha: 0.16)
                      : p.windowBg,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: isRecording ? p.accent : p.divider,
                  ),
                ),
                child: Text(
                  isRecording
                      ? '请按下新快捷键（Esc 取消）'
                      : (binding?.displayText ?? '未设置（点击录制）'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: isRecording
                        ? p.accent
                        : (enabled ? p.textPrimary : p.textTertiary),
                  ),
                ),
              ),
            ),
          ),
          if (binding != null && enabled && !isRecording)
            IconButton(
              tooltip: '清除快捷键',
              visualDensity: VisualDensity.compact,
              onPressed: onClear,
              icon: Icon(
                CupertinoIcons.xmark_circle,
                size: 15,
                color: p.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}
