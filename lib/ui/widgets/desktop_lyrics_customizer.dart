import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/settings_models.dart';
import '../../providers/player_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';

Future<void> showDesktopLyricsCustomizerDialog(BuildContext context) {
  final p = context.palette;
  final isMobile = isMobileUi(context);
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return Dialog(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isMobile ? 14 : 32,
          vertical: isMobile ? 24 : 32,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.divider),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.textformat, size: 18, color: p.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '桌面歌词与全局歌词自定义',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 20,
                        color: p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(color: p.divider, height: 1),
              const Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: 16),
                  child: DesktopAndGlobalLyricsPanel(insideModal: true),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class DesktopAndGlobalLyricsPanel extends ConsumerWidget {
  final bool insideModal;

  const DesktopAndGlobalLyricsPanel({
    super.key,
    this.insideModal = false,
  });

  static List<({String label, String family})> _fontOptions() {
    if (Platform.isWindows) {
      return const [
        (label: '系统默认', family: ''),
        (label: '微软雅黑', family: 'Microsoft YaHei UI'),
        (label: 'Segoe UI', family: 'Segoe UI'),
        (label: '黑体', family: 'SimHei'),
        (label: '楷体', family: 'KaiTi'),
        (label: '宋体', family: 'SimSun'),
      ];
    }
    return const [
      (label: '系统默认', family: ''),
      (label: '无衬线', family: 'sans-serif'),
      (label: '衬线体', family: 'serif'),
      (label: '等宽体', family: 'monospace'),
    ];
  }

  static const _activeSwatches = [
    Color(0xFFFA243C),
    Color(0xFF14B866),
    Color(0xFF0A84FF),
    Color(0xFFFFD60A),
    Color(0xFFFF6482),
    Color(0xFFBF5AF2),
    Color(0xFFFFFFFF),
  ];

  static const _inactiveSwatches = [
    Color(0xFFF2F2F7),
    Color(0xB3FFFFFF),
    Color(0xFFD1D1D6),
    Color(0xFF63E6E2),
    Color(0xFF2C2C2E),
  ];

  static const _strokeSwatches = [
    Color(0xE6000000),
    Color(0xCC1C1C1E),
    Color(0xCCFFFFFF),
    Color(0xCC0A84FF),
  ];

  static const _bgSwatches = [
    Color(0xFF141418),
    Color(0xFF000000),
    Color(0xFF1E293B),
    Color(0xFF3A1C24),
    Color(0xFFF2F2F7),
  ];

  Future<void> _pickHexColor(
    BuildContext context, {
    required String title,
    required Color initial,
    required ValueChanged<Color> onPicked,
  }) async {
    final p = context.palette;
    final ctrl = TextEditingController(
      text:
          '#${initial.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
    );
    var preview = initial.withAlpha(255);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              backgroundColor: ThemePalette.ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 44,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: preview,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctrl,
                    style: const TextStyle(color: Colors.white),
                    cursorColor: Colors.white,
                    decoration: InputDecoration(
                      labelText: 'Hex 颜色 (如 #FA243C)',
                      labelStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12.5,
                      ),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: 0.22),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Colors.white),
                      ),
                    ),
                    onChanged: (v) {
                      final hex = v.trim().replaceAll('#', '');
                      if (hex.length == 6) {
                        final parsed = int.tryParse('FF$hex', radix: 16);
                        if (parsed != null) {
                          setState(() => preview = Color(parsed));
                        }
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    onPicked(preview.withAlpha(initial.a < 0.05 ? 230 : 255));
                    Navigator.of(ctx).pop();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text(
                    '应用',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final settings = ref.watch(settingsProvider);
    final cfg = settings.desktopLyrics;
    final notifier = ref.read(settingsProvider.notifier);
    final playerNotifier = ref.read(playerProvider.notifier);
    final playerState = ref.watch(playerProvider);

    void updateCfg(DesktopLyricsConfig next) =>
        notifier.updateDesktopLyricsConfig(next);

    String formatOffsetLabel(int ms) {
      if (ms == 0) return '0.0 秒（精准同步）';
      final sec = (ms / 1000).toStringAsFixed(1);
      return ms > 0 ? '+$sec 秒（提前）' : '$sec 秒（延后）';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Live visual preview
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: ValueListenableBuilder<Duration>(
            valueListenable: playerNotifier.positionNotifier,
            builder: (context, livePos, _) {
              final playerFrame = playerState.resolveLyricFrame(
                twoLineMode: cfg.twoLineMode,
                showTranslation: cfg.showTranslation,
                timeOffsetMs: cfg.timeOffsetMs,
                positionOverride: livePos,
              );
              final previewMain = playerFrame.mainLine.isNotEmpty
                  ? playerFrame.mainLine
                  : '光影律动，纯粹听歌 — Lumen Music';
              final previewSub = playerFrame.subLine.isNotEmpty
                  ? playerFrame.subLine
                  : (cfg.twoLineMode ? 'Lumen Music Desktop Lyrics Preview' : '');
              return _DesktopLyricsPreviewCard(
                config: cfg,
                mainLine: previewMain,
                subLine: previewSub,
                progress: cfg.karaokeHighlight
                    ? (playerFrame.mainLine.isNotEmpty
                        ? playerFrame.lineProgress
                        : 0.62)
                    : 1.0,
              );
            },
          ),
        ),

        _ToggleTile(
          title: Platform.isAndroid ? '开启桌面悬浮歌词' : '开启桌面歌词',
          subtitle: Platform.isAndroid
              ? '使用系统悬浮窗在其他应用上层实时显示歌词'
              : '置顶透明浮窗显示歌词，最小化到托盘后依然可见',
          value: cfg.enabled,
          onChanged: notifier.setDesktopLyricsEnabled,
        ),
        Divider(color: p.divider, height: 1),
        _ToggleTile(
          title: '锁定歌词穿透',
          subtitle: Platform.isAndroid
              ? '开启后悬浮歌词不拦截触摸点击（可在通知栏或本页解锁）'
              : '开启后鼠标点击穿透到桌面底层窗口（可通过托盘图标或应用顶部按钮解锁）',
          value: cfg.locked,
          onChanged: notifier.setDesktopLyricsLocked,
        ),
        Divider(color: p.divider, height: 1),
        _ToggleTile(
          title: '双行歌词显示',
          subtitle: '同时展示当前歌词与译文或下一句预告',
          value: cfg.twoLineMode,
          onChanged: (v) => updateCfg(cfg.copyWith(twoLineMode: v)),
        ),
        Divider(color: p.divider, height: 1),
        _ToggleTile(
          title: '桌面歌词显示双语翻译',
          subtitle: '优先在第二行展示外文歌曲中文翻译',
          value: cfg.showTranslation,
          onChanged: (v) => updateCfg(cfg.copyWith(showTranslation: v)),
        ),
        Divider(color: p.divider, height: 1),
        _ToggleTile(
          title: '卡拉OK逐行染色高亮',
          subtitle: '随播放进度平滑填充已唱文字颜色',
          value: cfg.karaokeHighlight,
          onChanged: (v) => updateCfg(cfg.copyWith(karaokeHighlight: v)),
        ),
        Divider(color: p.divider, height: 1),

        // Time sync calibration
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '歌词时间同步微调',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '若使用蓝牙耳机延迟或个别歌曲偏移，可手动微调提前或延后',
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatOffsetLabel(cfg.timeOffsetMs),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                  activeTrackColor: p.accent,
                  inactiveTrackColor: p.divider,
                  thumbColor: p.accent,
                  overlayColor: p.accent.withValues(alpha: 0.16),
                ),
                child: Slider(
                  value: (cfg.timeOffsetMs / 1000.0).clamp(-3.0, 3.0),
                  min: -3.0,
                  max: 3.0,
                  divisions: 60,
                  onChanged: (v) =>
                      updateCfg(cfg.copyWith(timeOffsetMs: (v * 1000).round())),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final step in const [
                    (label: '-0.5s', delta: -500),
                    (label: '-0.1s', delta: -100),
                    (label: '归零', delta: 0),
                    (label: '+0.1s', delta: 100),
                    (label: '+0.5s', delta: 500),
                  ])
                    OutlinedButton(
                      onPressed: () {
                        final nextMs = step.delta == 0
                            ? 0
                            : (cfg.timeOffsetMs + step.delta)
                                .clamp(-5000, 5000);
                        updateCfg(cfg.copyWith(timeOffsetMs: nextMs));
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(52, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        side: BorderSide(
                          color: step.delta == 0 && cfg.timeOffsetMs == 0
                              ? p.accent
                              : p.divider,
                        ),
                      ),
                      child: Text(
                        step.label,
                        style: TextStyle(
                          fontSize: 12,
                          color: step.delta == 0 && cfg.timeOffsetMs == 0
                              ? p.accent
                              : p.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        Divider(color: p.divider, height: 1),

        // Alignment
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Text(
                '歌词对齐方式',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
              CupertinoSlidingSegmentedControl<DesktopLyricAlign>(
                groupValue: cfg.textAlign,
                backgroundColor: p.windowBg,
                thumbColor: p.surfaceElevated,
                children: {
                  for (final a in DesktopLyricAlign.values)
                    a: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        a.label,
                        style: TextStyle(fontSize: 12, color: p.textPrimary),
                      ),
                    ),
                },
                onValueChanged: (v) {
                  if (v != null) updateCfg(cfg.copyWith(textAlign: v));
                },
              ),
            ],
          ),
        ),
        Divider(color: p.divider, height: 1),

        // Font family & weight
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '字体样式与粗细',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in _fontOptions())
                    ChoiceChip(
                      label: Text(f.label),
                      selected: cfg.fontFamily == f.family,
                      selectedColor: p.accent,
                      backgroundColor: p.surfaceElevated,
                      side: BorderSide(
                        color: cfg.fontFamily == f.family ? p.accent : p.divider,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: cfg.fontFamily == f.family
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: cfg.fontFamily == f.family
                            ? Colors.white
                            : p.textPrimary,
                      ),
                      showCheckmark: false,
                      onSelected: (_) =>
                          updateCfg(cfg.copyWith(fontFamily: f.family)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final w in const [
                    (label: '常规', val: 400),
                    (label: '中等', val: 500),
                    (label: '半粗', val: 600),
                    (label: '粗体', val: 700),
                    (label: '特粗', val: 800),
                  ])
                    ChoiceChip(
                      label: Text(w.label),
                      selected: cfg.fontWeight == w.val,
                      selectedColor: p.accent,
                      backgroundColor: p.surfaceElevated,
                      side: BorderSide(
                        color: cfg.fontWeight == w.val ? p.accent : p.divider,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: cfg.fontWeight == w.val
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: cfg.fontWeight == w.val
                            ? Colors.white
                            : p.textPrimary,
                      ),
                      showCheckmark: false,
                      onSelected: (_) =>
                          updateCfg(cfg.copyWith(fontWeight: w.val)),
                    ),
                ],
              ),
            ],
          ),
        ),
        Divider(color: p.divider, height: 1),

        // Sliders
        _SliderRow(
          label: '字体大小',
          valueLabel: '${cfg.fontSize.round()} px',
          value: cfg.fontSize,
          min: 16,
          max: 44,
          onChanged: (v) => updateCfg(cfg.copyWith(fontSize: v)),
        ),
        _SliderRow(
          label: '描边阴影强度',
          valueLabel: cfg.strokeWidth == 0
              ? '关闭'
              : cfg.strokeWidth.toStringAsFixed(1),
          value: cfg.strokeWidth,
          min: 0,
          max: 4.0,
          onChanged: (v) => updateCfg(cfg.copyWith(strokeWidth: v)),
        ),
        _SliderRow(
          label: '背景底框透明度',
          valueLabel: cfg.backgroundOpacity <= 0.01
              ? '全透明'
              : '${(cfg.backgroundOpacity * 100).round()}%',
          value: cfg.backgroundOpacity,
          min: 0.0,
          max: 0.90,
          onChanged: (v) => updateCfg(cfg.copyWith(backgroundOpacity: v)),
        ),
        _SliderRow(
          label: '底框圆角半径',
          valueLabel: '${cfg.cornerRadius.round()} px',
          value: cfg.cornerRadius,
          min: 0,
          max: 26,
          onChanged: (v) => updateCfg(cfg.copyWith(cornerRadius: v)),
        ),
        if (Platform.isWindows) ...[
          _SliderRow(
            label: '窗口宽度',
            valueLabel: '${cfg.windowWidth.round()} px',
            value: cfg.windowWidth,
            min: 440,
            max: 1120,
            onChanged: (v) => updateCfg(cfg.copyWith(windowWidth: v)),
          ),
          _SliderRow(
            label: '窗口高度',
            valueLabel: '${cfg.windowHeight.round()} px',
            value: cfg.windowHeight,
            min: 76,
            max: 210,
            onChanged: (v) => updateCfg(cfg.copyWith(windowHeight: v)),
          ),
        ],
        Divider(color: p.divider, height: 1),

        // Colors
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ColorRowPicker(
                title: '已唱 / 主歌词高亮色',
                selectedColor: cfg.activeColor,
                presets: _activeSwatches,
                onSelect: (c) =>
                    updateCfg(cfg.copyWith(activeColorValue: c.toARGB32())),
                onCustom: () => _pickHexColor(
                  context,
                  title: '自定义主歌词颜色',
                  initial: cfg.activeColor,
                  onPicked: (c) => updateCfg(
                    cfg.copyWith(activeColorValue: c.toARGB32()),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _ColorRowPicker(
                title: '未唱 / 第二行文字色',
                selectedColor: cfg.inactiveColor,
                presets: _inactiveSwatches,
                onSelect: (c) =>
                    updateCfg(cfg.copyWith(inactiveColorValue: c.toARGB32())),
                onCustom: () => _pickHexColor(
                  context,
                  title: '自定义未唱文字颜色',
                  initial: cfg.inactiveColor,
                  onPicked: (c) => updateCfg(
                    cfg.copyWith(inactiveColorValue: c.toARGB32()),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _ColorRowPicker(
                title: '文字描边色',
                selectedColor: cfg.strokeColor,
                presets: _strokeSwatches,
                onSelect: (c) =>
                    updateCfg(cfg.copyWith(strokeColorValue: c.toARGB32())),
                onCustom: () => _pickHexColor(
                  context,
                  title: '自定义文字描边颜色',
                  initial: cfg.strokeColor,
                  onPicked: (c) => updateCfg(
                    cfg.copyWith(
                      strokeColorValue: c.withAlpha(230).toARGB32(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _ColorRowPicker(
                title: '背景底框颜色',
                selectedColor: cfg.backgroundColor,
                presets: _bgSwatches,
                onSelect: (c) =>
                    updateCfg(cfg.copyWith(backgroundColorValue: c.toARGB32())),
                onCustom: () => _pickHexColor(
                  context,
                  title: '自定义背景底框颜色',
                  initial: cfg.backgroundColor,
                  onPicked: (c) => updateCfg(
                    cfg.copyWith(backgroundColorValue: c.toARGB32()),
                  ),
                ),
              ),
            ],
          ),
        ),

        Divider(color: p.divider, height: 1),

        // Global Lyrics section
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              Icon(CupertinoIcons.globe, size: 15, color: p.accent),
              const SizedBox(width: 6),
              Text(
                '全局歌词联动',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
        _ToggleTile(
          title: '应用内播放栏显示实时歌词',
          subtitle: Platform.isWindows
              ? '浏览其他页面时，顶部播放控制栏实时滚动显示当前歌词'
              : '浏览歌单或资料库时，底部迷你播放条实时同步显示当前歌词',
          value: isMobileUi(context)
              ? settings.miniPlayerLyrics
              : settings.enableInAppGlobalLyricBar,
          onChanged: isMobileUi(context)
              ? notifier.setMiniPlayerLyrics
              : notifier.setEnableInAppGlobalLyricBar,
        ),
        Divider(color: p.divider, height: 1),
        _ToggleTile(
          title: '系统状态栏 / 灵动岛与通知栏全局歌词',
          subtitle: Platform.isAndroid
              ? '通过系统媒体通知与 Ticker 向状态栏及小米灵动岛广播实时歌词'
              : '同步更新系统托盘与全局歌词状态信息',
          value: settings.enableGlobalStatusBarLyrics,
          onChanged: notifier.setEnableGlobalStatusBarLyrics,
        ),
        if (Platform.isAndroid && settings.enableGlobalStatusBarLyrics) ...[
          Divider(color: p.divider, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '灵动岛 / 通知栏展示方式',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in GlobalStatusLyricMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: settings.globalStatusLyricMode == mode,
                        selectedColor: p.accent,
                        backgroundColor: p.surfaceElevated,
                        side: BorderSide(
                          color: settings.globalStatusLyricMode == mode
                              ? p.accent
                              : p.divider,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: settings.globalStatusLyricMode == mode
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: settings.globalStatusLyricMode == mode
                              ? Colors.white
                              : p.textPrimary,
                        ),
                        showCheckmark: false,
                        onSelected: (_) =>
                            notifier.setGlobalStatusLyricMode(mode),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        Divider(color: p.divider, height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => updateCfg(cfg.copyWith(clearPosition: true)),
                icon: Icon(
                  CupertinoIcons.arrow_up_left_arrow_down_right,
                  size: 14,
                  color: p.textPrimary,
                ),
                label: Text(
                  '重置桌面歌词位置',
                  style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: p.divider),
                ),
              ),
              OutlinedButton.icon(
                onPressed: notifier.resetDesktopLyricsConfig,
                icon: Icon(
                  CupertinoIcons.refresh,
                  size: 14,
                  color: p.accent,
                ),
                label: Text(
                  '恢复默认样式',
                  style: TextStyle(fontSize: 12.5, color: p.accent),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: p.accent.withValues(alpha: 0.4)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DesktopLyricsPreviewCard extends StatelessWidget {
  final DesktopLyricsConfig config;
  final String mainLine;
  final String subLine;
  final double progress;

  const _DesktopLyricsPreviewCard({
    required this.config,
    required this.mainLine,
    required this.subLine,
    required this.progress,
  });

  FontWeight _toWeight(int w) {
    if (w >= 800) return FontWeight.w800;
    if (w >= 700) return FontWeight.w700;
    if (w >= 600) return FontWeight.w600;
    if (w >= 500) return FontWeight.w500;
    return FontWeight.w400;
  }

  TextAlign _toAlign(DesktopLyricAlign align) => switch (align) {
        DesktopLyricAlign.left => TextAlign.left,
        DesktopLyricAlign.center => TextAlign.center,
        DesktopLyricAlign.right => TextAlign.right,
      };

  CrossAxisAlignment _toCrossAxis(DesktopLyricAlign align) => switch (align) {
        DesktopLyricAlign.left => CrossAxisAlignment.start,
        DesktopLyricAlign.center => CrossAxisAlignment.center,
        DesktopLyricAlign.right => CrossAxisAlignment.end,
      };

  @override
  Widget build(BuildContext context) {
    final fontSize = (config.fontSize * 0.78).clamp(14.0, 32.0);
    final weight = _toWeight(config.fontWeight);
    final align = _toAlign(config.textAlign);
    final family = config.fontFamily.isEmpty ? null : config.fontFamily;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF283048),
            Color(0xFF432F4A),
            Color(0xFF1F2B38),
          ],
        ),
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: config.backgroundColor.withValues(alpha: config.backgroundOpacity),
          borderRadius: BorderRadius.circular(config.cornerRadius),
          border: config.backgroundOpacity > 0.02
              ? Border.all(color: Colors.white.withValues(alpha: 0.12))
              : null,
        ),
        child: Column(
          crossAxisAlignment: _toCrossAxis(config.textAlign),
          mainAxisSize: MainAxisSize.min,
          children: [
            _StrokedKaraokeText(
              text: mainLine,
              fontSize: fontSize,
              fontWeight: weight,
              fontFamily: family,
              textAlign: align,
              activeColor: config.activeColor,
              inactiveColor: config.inactiveColor,
              strokeColor: config.strokeColor,
              strokeWidth: config.strokeWidth,
              progress: progress,
            ),
            if (config.twoLineMode && subLine.isNotEmpty) ...[
              const SizedBox(height: 5),
              _StrokedKaraokeText(
                text: subLine,
                fontSize: (fontSize * 0.65).clamp(11.0, 20.0),
                fontWeight: FontWeight.w500,
                fontFamily: family,
                textAlign: align,
                activeColor: config.inactiveColor.withValues(alpha: 0.88),
                inactiveColor: config.inactiveColor.withValues(alpha: 0.88),
                strokeColor: config.strokeColor,
                strokeWidth: config.strokeWidth * 0.8,
                progress: 1.0,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StrokedKaraokeText extends StatelessWidget {
  final String text;
  final double fontSize;
  final FontWeight fontWeight;
  final String? fontFamily;
  final TextAlign textAlign;
  final Color activeColor;
  final Color inactiveColor;
  final Color strokeColor;
  final double strokeWidth;
  final double progress;

  const _StrokedKaraokeText({
    required this.text,
    required this.fontSize,
    required this.fontWeight,
    this.fontFamily,
    required this.textAlign,
    required this.activeColor,
    required this.inactiveColor,
    required this.strokeColor,
    required this.strokeWidth,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFamily: fontFamily,
      height: 1.25,
    );

    Widget buildStyledText(Color color) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: baseStyle.copyWith(color: color),
        );

    return Stack(
      children: [
        if (strokeWidth > 0.05)
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = strokeWidth * 2
                ..strokeJoin = StrokeJoin.round
                ..color = strokeColor,
            ),
          ),
        buildStyledText(inactiveColor),
        ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: progress.clamp(0.0, 1.0),
            child: buildStyledText(activeColor),
          ),
        ),
      ],
    );
  }
}

class _ToggleTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleTile({
    required this.title,
    required this.subtitle,
    required this.value,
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
                    color: p.textPrimary,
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
          const SizedBox(width: 12),
          CupertinoSwitch(
            value: value,
            activeTrackColor: p.accent,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: p.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              activeTrackColor: p.accent,
              inactiveTrackColor: p.divider,
              thumbColor: p.accent,
              overlayColor: p.accent.withValues(alpha: 0.16),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorRowPicker extends StatelessWidget {
  final String title;
  final Color selectedColor;
  final List<Color> presets;
  final ValueChanged<Color> onSelect;
  final VoidCallback onCustom;

  const _ColorRowPicker({
    required this.title,
    required this.selectedColor,
    required this.presets,
    required this.onSelect,
    required this.onCustom,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final selVal = selectedColor.toARGB32();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: p.textPrimary,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: onCustom,
              child: Text(
                '自定义',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final c in presets)
              GestureDetector(
                onTap: () => onSelect(c),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selVal == c.toARGB32() ? p.accent : p.divider,
                      width: selVal == c.toARGB32() ? 2.4 : 1,
                    ),
                  ),
                ),
              ),
            if (!presets.any((e) => e.toARGB32() == selVal))
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: selectedColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.accent, width: 2.4),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
