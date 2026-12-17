import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/recommend/music_taste.dart';
import '../../models/music_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../../theme/phone_text_scale.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';
import '../widgets/taste_tile.dart';

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});

  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  MusicPlatform? _platformFilter;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final asyncTopLists = ref.watch(topListsProvider);
    final aggregationMode =
        ref.watch(settingsProvider.select((s) => s.aggregationMode));
    final activePlatform = ref.watch(effectivePlatformProvider);

    final isMobile = isMobileUi(context);
    final hPad = responsiveHorizontalPadding(context);
    final lists = asyncTopLists.value ?? const <PlaylistItem>[];
    final filtered = aggregationMode && _platformFilter != null
        ? lists.where((e) => e.platform == _platformFilter).toList()
        : lists;
    final header = <Widget>[
        Row(
          children: [
            PageTitle(isMobile ? '新发现' : '浏览'),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => showPlatformAccountMenu(context),
              child: aggregationMode
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.accentSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        '多平台榜单',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.accent,
                        ),
                      ),
                    )
                  : PlatformLabelChip(
                      platform: activePlatform,
                      compact: isMobile,
                    ),
            ),
          ],
        ),
        if (!isMobile) ...[
          const SizedBox(height: 8),
          Divider(color: p.divider, height: 1),
        ],
        if (isMobile) ...[
          const SizedBox(height: 18),
          const _SectionTitle('按口味浏览'),
          const SizedBox(height: 12),
          const _TasteGrid(),
          const SizedBox(height: 26),
          const _SectionTitle('排行榜'),
        ],
        if (aggregationMode) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PlatformFilterChip(
                label: '全部 (${lists.length})',
                selected: _platformFilter == null,
                accent: p.accent,
                p: p,
                onTap: () => setState(() => _platformFilter = null),
              ),
              for (final platform in MusicPlatform.values)
                _PlatformFilterChip(
                  label:
                      '${platform.code} ${platform.label} (${lists.where((e) => e.platform == platform).length})',
                  selected: _platformFilter == platform,
                  accent: Color(platform.colorValue),
                  p: p,
                  onTap: () => setState(() => _platformFilter = platform),
                ),
            ],
          ),
        ],
        if (!isMobile) ...[
          const SizedBox(height: 22),
          const _SectionTitle('排行榜'),
        ],
        SizedBox(height: isMobile ? 12 : 16),
        if (asyncTopLists.isLoading && lists.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: CupertinoActivityIndicator(radius: 13),
          )
        else if (asyncTopLists.hasError && lists.isEmpty)
          Center(
            child: TextButton.icon(
              onPressed: () => ref.invalidate(topListsProvider),
              icon: Icon(CupertinoIcons.refresh, size: 15, color: p.accent),
              label: Text(
                '排行榜没有加载出来，点按重试',
                style: TextStyle(color: p.accent),
              ),
            ),
          ),
    ];
    return CustomScrollView(
      key: RouteStorageScope.scrollKey(context, 'browse'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, isMobile ? 16 : 24, hPad, 0),
          sliver: SliverList.list(children: header),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, isMobile ? kMobileBarsExtent : 48),
          sliver: SliverCardGrid(
            itemCount: filtered.length,
            desktopCardWidth: 176,
            itemBuilder: (context, index, cardWidth) {
              final item = filtered[index];
              return PlaylistCard(
                playlist: item,
                width: cardWidth,
                onTap: () => ref
                    .read(navigationProvider.notifier)
                    .openPlaylistItem(item),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final isMobile = isMobileUi(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: isMobile ? 21 : 19,
        fontWeight: isMobile ? FontWeight.w700 : FontWeight.w600,
        color: context.palette.textPrimary,
      ),
    );
  }
}

/// Coloured tiles that lead to every language and style.
class _TasteGrid extends ConsumerWidget {
  const _TasteGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final columns = constraints.maxWidth >= 480 ? 4 : 3;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final taste in MusicTaste.values)
              TasteTile(
                taste: taste,
                width: width.floorToDouble(),
                height: 82,
                onTap: () =>
                    ref.read(navigationProvider.notifier).openTaste(taste),
              ),
          ],
        );
      },
    );
  }
}

class _PlatformFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final ThemePalette p;
  final VoidCallback onTap;

  const _PlatformFilterChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.p,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : p.surfaceCard,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? accent : p.outline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : p.textPrimary,
          ),
        ),
      ),
    );
  }
}
