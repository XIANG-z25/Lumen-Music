import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';

/// The lengths offered with one tap, in minutes.
const sleepTimerPresets = [10, 20, 30, 45, 60, 90];

/// 1:05:09 or 05:09.
String formatSleepCountdown(Duration d) {
  final mins = (d.inMinutes % 60).toString().padLeft(2, '0');
  final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$mins:$secs' : '$mins:$secs';
}

/// Chooses when playback stops by itself.
Future<void> showSleepTimerSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) {
        final p = sheetContext.palette;
        return Material(
          color: p.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.textTertiary.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SleepTimerPanel(
                    onChosen: (message) {
                      Navigator.of(sheetContext).pop();
                      if (message.isNotEmpty) showAppToast(context, message);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

/// The choices of the sleep timer. In the sheet [onChosen] closes it; in the
/// settings it is left out and the panel simply shows the new state.
class SleepTimerPanel extends ConsumerStatefulWidget {
  final ValueChanged<String>? onChosen;

  const SleepTimerPanel({super.key, this.onChosen});

  @override
  ConsumerState<SleepTimerPanel> createState() => _SleepTimerPanelState();
}

class _SleepTimerPanelState extends ConsumerState<SleepTimerPanel> {
  bool _customOpen = false;

  /// The last length set on the wheel, offered again next time.
  static Duration _custom = const Duration(minutes: 25);

  bool get _inSheet => widget.onChosen != null;

  void _start(int minutes) {
    final settings = ref.read(settingsProvider.notifier);
    settings.startSleepTimer(Duration(minutes: minutes), announce: !_inSheet);
    setState(() => _customOpen = false);
    final action = ref.read(settingsProvider).sleepTimerAction.label;
    widget.onChosen?.call('${formatSleepLength(minutes)}后$action');
  }

  void _turnOff() {
    final wasActive = ref.read(settingsProvider).hasActiveSleepTimer;
    ref.read(settingsProvider.notifier).cancelSleepTimer(announce: !_inSheet);
    setState(() => _customOpen = false);
    widget.onChosen?.call(wasActive ? '已关闭定时' : '');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (remaining, chosen, waiting, finishTrack, action) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.sleepTimerRemaining,
          s.sleepTimerMinutes,
          s.sleepAfterCurrentTrack,
          s.sleepFinishTrack,
          s.sleepTimerAction,
        ),
      ),
    );
    final counting = remaining != null;
    final customChosen =
        counting && chosen != null && !sleepTimerPresets.contains(chosen);

    final tiles = <Widget>[
      _SleepTile(
        title: '不开启',
        selected: !counting && !waiting,
        onTap: _turnOff,
      ),
      for (final minutes in sleepTimerPresets)
        _SleepTile(
          title: '$minutes',
          unit: '分钟',
          selected: counting && chosen == minutes,
          onTap: () => _start(minutes),
        ),
      _SleepTile(
        title: customChosen ? _shortLength(chosen) : '自定义',
        unit: customChosen ? (chosen >= 60 ? '小时' : '分钟') : null,
        selected: customChosen,
        open: _customOpen && !customChosen,
        onTap: () => setState(() => _customOpen = !_customOpen),
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_inSheet) ...[
          Text(
            '定时关闭',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
        ],
        _StatusLine(
          remaining: remaining,
          waiting: waiting,
          actionLabel: action.label,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final width = (constraints.maxWidth - gap * 3) / 4;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final tile in tiles) SizedBox(width: width, child: tile),
              ],
            );
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _customOpen
              ? _CustomPicker(
                  initial: _custom,
                  onChanged: (d) => _custom = d,
                  onStart: () {
                    if (_custom.inMinutes > 0) _start(_custom.inMinutes);
                  },
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '播完整首歌再停止',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '时间到了正在播的歌会放完，不会中途断掉',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            CupertinoSwitch(
              value: finishTrack,
              activeTrackColor: p.accent,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).setSleepFinishTrack(v),
            ),
          ],
        ),
      ],
    );
  }

  static String _shortLength(int minutes) {
    if (minutes < 60) return '$minutes';
    final m = minutes % 60;
    return m == 0
        ? '${minutes ~/ 60}'
        : '${minutes ~/ 60}:${m.toString().padLeft(2, '0')}';
  }
}

class _StatusLine extends StatelessWidget {
  final Duration? remaining;
  final bool waiting;
  final String actionLabel;

  const _StatusLine({
    required this.remaining,
    required this.waiting,
    required this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final remaining = this.remaining;
    if (remaining == null && !waiting) {
      return Text(
        '选好时长，到点后自动$actionLabel',
        style: TextStyle(fontSize: 13.5, color: p.textSecondary),
      );
    }
    return Row(
      children: [
        Icon(CupertinoIcons.moon_zzz_fill, size: 16, color: p.accent),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (remaining != null) ...[
                  TextSpan(
                    text: formatSleepCountdown(remaining),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  TextSpan(text: ' 后$actionLabel'),
                ] else
                  TextSpan(text: '这首歌播完后$actionLabel'),
              ],
            ),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: p.accent,
            ),
          ),
        ),
      ],
    );
  }
}

class _SleepTile extends StatelessWidget {
  final String title;
  final String? unit;
  final bool selected;

  /// Its choices are showing, though nothing has been started yet.
  final bool open;
  final VoidCallback onTap;

  const _SleepTile({
    required this.title,
    required this.selected,
    required this.onTap,
    this.unit,
    this.open = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? Colors.white : (open ? p.accent : p.textPrimary);
    final unit = this.unit;
    return Semantics(
      button: true,
      selected: selected,
      label: unit == null ? title : '$title $unit',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? p.accent
                : (open ? p.accent.withValues(alpha: 0.14) : p.surfaceElevated),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: open ? p.accent : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: unit == null ? 15 : 20,
                    height: 1.15,
                    fontWeight: unit == null
                        ? FontWeight.w600
                        : FontWeight.w700,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (unit != null)
                  Text(
                    unit,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.2,
                      color: selected
                          ? Colors.white.withValues(alpha: 0.85)
                          : p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomPicker extends StatefulWidget {
  final Duration initial;
  final ValueChanged<Duration> onChanged;
  final VoidCallback onStart;

  const _CustomPicker({
    required this.initial,
    required this.onChanged,
    required this.onStart,
  });

  @override
  State<_CustomPicker> createState() => _CustomPickerState();
}

class _CustomPickerState extends State<_CustomPicker> {
  late int _hours = widget.initial.inHours.clamp(0, 12);
  late int _minutes = widget.initial.inMinutes % 60;

  int get _total => _hours * 60 + _minutes;

  void _changed() => widget.onChanged(Duration(minutes: _total));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final rowHeight = 22 * scale + 16;
    final numberStyle = TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w500,
      color: p.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unitStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: p.textSecondary,
    );

    Widget wheel({
      required int count,
      required int initial,
      required bool looping,
      required ValueChanged<int> onChanged,
    }) => SizedBox(
      width: 30 * scale + 30,
      height: rowHeight * 4,
      child: CupertinoPicker(
        itemExtent: rowHeight,
        looping: looping,
        selectionOverlay: const SizedBox.shrink(),
        scrollController: FixedExtentScrollController(initialItem: initial),
        onSelectedItemChanged: onChanged,
        children: [
          for (var i = 0; i < count; i++)
            Center(child: Text('$i', style: numberStyle)),
        ],
      ),
    );

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              // The row that counts.
              Container(
                height: rowHeight,
                decoration: BoxDecoration(
                  color: p.textPrimary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  wheel(
                    count: 13,
                    initial: _hours,
                    looping: false,
                    onChanged: (v) {
                      setState(() => _hours = v);
                      _changed();
                    },
                  ),
                  Text('小时', style: unitStyle),
                  const SizedBox(width: 28),
                  wheel(
                    count: 60,
                    initial: _minutes,
                    looping: true,
                    onChanged: (v) {
                      setState(() => _minutes = v);
                      _changed();
                    },
                  ),
                  Text('分钟', style: unitStyle),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _total > 0 ? widget.onStart : null,
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: p.textPrimary.withValues(alpha: 0.08),
                disabledForegroundColor: p.textTertiary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _total > 0 ? '定时 ${formatSleepLength(_total)}' : '请选择时长',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
