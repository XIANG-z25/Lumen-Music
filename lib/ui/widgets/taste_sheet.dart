import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/recommend/music_taste.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';

/// Lets the listener choose what the home page recommends.
Future<void> showTasteSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const _TasteSheet(),
    );

class TasteChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const TasteChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          decoration: BoxDecoration(
            color: selected ? p.accent : p.surfaceCard,
            borderRadius: BorderRadius.circular(17),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : p.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TasteSheet extends ConsumerStatefulWidget {
  const _TasteSheet();

  @override
  ConsumerState<_TasteSheet> createState() => _TasteSheetState();
}

class _TasteSheetState extends ConsumerState<_TasteSheet> {
  late final SettingsNotifier _settings;
  late final Set<MusicTaste> _chosen;

  @override
  void initState() {
    super.initState();
    // Read right away: `ref` is gone by the time the choice gets applied.
    _settings = ref.read(settingsProvider.notifier);
    _chosen = {...ref.read(settingsProvider).tastes};
  }

  void _toggle(MusicTaste taste) {
    if (_chosen.length == 1 && _chosen.contains(taste)) return;
    setState(() {
      if (!_chosen.remove(taste)) _chosen.add(taste);
    });
  }

  @override
  void deactivate() {
    // Applied on closing, so that the page does not reload with every tap.
    final chosen = {..._chosen};
    scheduleMicrotask(() => _settings.setTastes(chosen));
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final muted = ref.watch(settingsProvider.select((s) => s.mutedArtists));

    Widget group(String title, Iterable<MusicTaste> tastes) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(fontSize: 13, color: p.textSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final taste in tastes)
                  TasteChip(
                    label: taste.label,
                    selected: _chosen.contains(taste),
                    onTap: () => _toggle(taste),
                  ),
              ],
            ),
          ],
        );

    return Material(
      color: p.surfaceCard,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: ColoredBox(
        // The chips need to stand out from the sheet itself.
        color: Colors.transparent,
        child: Theme(
          data: Theme.of(context).copyWith(
            extensions: [p.copyWith(surfaceCard: p.surfaceElevated)],
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.textTertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '推荐口味',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '主页会把选中的几种轮流混着推荐，每位歌手只出现一次。',
                    style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                  ),
                  group('语种', MusicTaste.values.take(5)),
                  group('风格', MusicTaste.values.skip(5)),
                  if (muted.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      '不再推荐的歌手（点一下恢复）',
                      style: TextStyle(fontSize: 13, color: p.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 10,
                      children: [
                        for (final name in muted)
                          InputChip(
                            label: Text(name),
                            labelStyle: TextStyle(
                              fontSize: 13,
                              color: p.textPrimary,
                            ),
                            backgroundColor: p.surfaceElevated,
                            side: BorderSide.none,
                            deleteIcon:
                                const Icon(CupertinoIcons.xmark, size: 13),
                            deleteIconColor: p.textSecondary,
                            onDeleted: () =>
                                _settings.setArtistMuted(name, false),
                            onPressed: () =>
                                _settings.setArtistMuted(name, false),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('完成'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
