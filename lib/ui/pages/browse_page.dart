import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/platform_account_menu.dart';
import '../widgets/platform_badge.dart';
import '../widgets/playlist_card.dart';
import '../widgets/route_scroll_scope.dart';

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
    final settings = ref.watch(settingsProvider);
    final activePlatform = ref.watch(effectivePlatformProvider);

    return asyncTopLists.when(
      loading: () => const Center(child: CupertinoActivityIndicator(radius: 14)),
      error: (err, _) => Center(
        child: Text(
          '加载排行榜失败: $err',
          style: TextStyle(color: p.textSecondary),
        ),
      ),
      data: (lists) {
        final isMobile = isMobileUi(context);
        final hPad = responsiveHorizontalPadding(context);
        final filtered = settings.aggregationMode && _platformFilter != null
            ? lists.where((e) => e.platform == _platformFilter).toList()
            : lists;
        return ListView(
          key: RouteStorageScope.scrollKey(context, 'browse'),
          padding: EdgeInsets.fromLTRB(
            hPad,
            isMobile ? 16 : 24,
            hPad,
            isMobile ? 136 : 48,
          ),
          children: [
            Row(
              children: [
                Text(
                  '浏览',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  onTap: () => showPlatformAccountMenu(context),
                  child: settings.aggregationMode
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
            const SizedBox(height: 8),
            Divider(color: p.divider, height: 1),
            if (settings.aggregationMode) ...[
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
            SizedBox(height: isMobile ? 14 : 22),
            Text(
              '排行榜',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            SizedBox(height: isMobile ? 12 : 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final cardWidth = responsiveGridCardWidth(
                  constraints.maxWidth,
                  desktopWidth: 176,
                );
                return Wrap(
                  spacing: isMobile ? 10 : 20,
                  runSpacing: isMobile ? 14 : 24,
                  children: [
                    for (final item in filtered)
                      PlaylistCard(
                        playlist: item,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openPlaylistItem(item),
                      ),
                  ],
                );
              },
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
            color: selected ? accent : p.divider,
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
