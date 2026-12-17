import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/navigation_provider.dart';
import '../../theme/apple_music_theme.dart';

/// Leads back to the page before. Takes no space on the first page of a tab.
class PageBackButton extends ConsumerWidget {
  const PageBackButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(navigationProvider.select((n) => n.canGoBack))) {
      return const SizedBox.shrink();
    }
    final p = context.palette;
    void goBack() => ref.read(navigationProvider.notifier).goBack();

    if (!isMobileUi(context)) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: goBack,
          icon: Icon(CupertinoIcons.chevron_back, size: 16, color: p.accent),
          label: Text(
            '返回',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: p.accent,
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Transform.translate(
        // The circle lines up with the page, its larger touch target does not.
        offset: const Offset(-6, 0),
        child: IconButton(
          tooltip: '返回',
          onPressed: goBack,
          icon: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.surfaceCard,
              shape: BoxShape.circle,
            ),
            child: Icon(
              CupertinoIcons.chevron_back,
              size: 18,
              color: p.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
