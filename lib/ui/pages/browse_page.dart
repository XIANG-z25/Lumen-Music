import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/library_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../widgets/playlist_card.dart';

class BrowsePage extends ConsumerWidget {
  const BrowsePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final asyncTopLists = ref.watch(topListsProvider);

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
        return ListView(
          padding: EdgeInsets.fromLTRB(
            hPad,
            isMobile ? 16 : 24,
            hPad,
            isMobile ? 136 : 48,
          ),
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
            const SizedBox(height: 8),
            Divider(color: p.divider, height: 1),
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
                    for (final item in lists)
                      PlaylistCard(
                        playlist: item,
                        width: cardWidth,
                        onTap: () => ref
                            .read(navigationProvider.notifier)
                            .openPlaylist(item.id, title: item.name),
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
