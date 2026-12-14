import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/music_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/apple_music_theme.dart';
import '../pages/login_dialog.dart';
import 'album_art.dart';
import 'platform_badge.dart';

/// Secondary menu opened from clicking the user avatar on Desktop or Mobile.
/// Lets the user toggle 「聚合模式」, switch the active single-platform source,
/// selectively log in / log out per platform (W / Q / K), or open Settings.
Future<void> showPlatformAccountMenu(
  BuildContext context, {
  Offset? anchor,
}) async {
  if (isMobileUi(context)) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _MobileAccountMenuSheet(),
    );
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: const _AccountMenuCard(),
      ),
    ),
  );
}

class _MobileAccountMenuSheet extends StatelessWidget {
  const _MobileAccountMenuSheet();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 12),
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
              const SizedBox(height: 8),
              const _AccountMenuBody(isSheet: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountMenuCard extends StatelessWidget {
  const _AccountMenuCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: const _AccountMenuBody(isSheet: false),
    );
  }
}

class _AccountMenuBody extends ConsumerWidget {
  final bool isSheet;

  const _AccountMenuBody({required this.isSheet});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final settings = ref.watch(settingsProvider);
    final auth = ref.watch(authProvider);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, isSheet ? 8 : 20, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '多平台账号与模式',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      settings.aggregationMode
                          ? '已开启聚合模式：多平台推荐、榜单、搜索、资料库与最近播放统一联动'
                          : '单平台模式：仅展示当前选定平台的曲库、推荐与搜索',
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isSheet)
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    CupertinoIcons.xmark_circle_fill,
                    color: p.textTertiary,
                    size: 20,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: settings.aggregationMode
                    ? p.accent.withValues(alpha: 0.45)
                    : p.divider,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.layers_alt_fill,
                  size: 19,
                  color: settings.aggregationMode ? p.accent : p.textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '聚合模式',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '关闭时仅显示当前切换平台；开启后多平台同屏展示',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                CupertinoSwitch(
                  value: settings.aggregationMode,
                  activeTrackColor: p.accent,
                  onChanged: (v) {
                    unawaited(
                      ref.read(settingsProvider.notifier).setAggregationMode(v),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '平台账号与切换',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final platform in MusicPlatform.values) ...[
            _PlatformAccountRow(
              platform: platform,
              session: auth.sessionFor(platform),
              isActiveSinglePlatform:
                  !settings.aggregationMode && settings.activePlatform == platform,
              aggregationMode: settings.aggregationMode,
              onSelectPlatform: () {
                unawaited(
                  ref.read(settingsProvider.notifier).setActivePlatform(platform),
                );
                Navigator.of(context).pop();
                showAppToast(context, '已切换到${platform.label}');
              },
              onLogin: () async {
                Navigator.of(context).pop();
                await showDialog<bool>(
                  context: context,
                  builder: (_) => LoginDialog(initialPlatform: platform),
                );
              },
              onLogout: () async {
                await ref.read(authProvider.notifier).logout(platform);
                if (context.mounted) {
                  showAppToast(context, '已退出${platform.label}');
                }
              },
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          Divider(color: p.divider, height: 1),
          const SizedBox(height: 8),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                Navigator.of(context).pop();
                ref.read(navigationProvider.notifier).openSettings();
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.settings, size: 18, color: p.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '打开个性化设置（主题、音效、快捷键等）',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 14,
                      color: p.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformAccountRow extends StatelessWidget {
  final MusicPlatform platform;
  final PlatformAccountSession? session;
  final bool isActiveSinglePlatform;
  final bool aggregationMode;
  final VoidCallback onSelectPlatform;
  final VoidCallback onLogin;
  final VoidCallback onLogout;

  const _PlatformAccountRow({
    required this.platform,
    required this.session,
    required this.isActiveSinglePlatform,
    required this.aggregationMode,
    required this.onSelectPlatform,
    required this.onLogin,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final loggedIn = session != null;
    final accentColor = Color(platform.colorValue);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: aggregationMode ? null : onSelectPlatform,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isActiveSinglePlatform
                ? accentColor.withValues(alpha: 0.1)
                : p.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActiveSinglePlatform
                  ? accentColor.withValues(alpha: 0.55)
                  : p.divider,
            ),
          ),
          child: Row(
            children: [
              if (loggedIn)
                AlbumArt(
                  url: session!.user.avatarUrl,
                  size: 36,
                  borderRadius: 18,
                )
              else
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    CupertinoIcons.person_crop_circle,
                    color: accentColor,
                    size: 20,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PlatformBadge(platform: platform, compact: true),
                        const SizedBox(width: 6),
                        Text(
                          platform.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      loggedIn
                          ? '${session!.user.nickname}${session!.user.vipType > 0 ? ' · VIP' : ''}'
                          : '未登录',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: loggedIn ? p.textSecondary : p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!aggregationMode)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: isActiveSinglePlatform
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            '当前',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        )
                      : TextButton(
                          onPressed: onSelectPlatform,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('切换', style: TextStyle(fontSize: 12)),
                        ),
                ),
              if (loggedIn)
                IconButton(
                  onPressed: onLogout,
                  tooltip: '退出${platform.shortLabel}',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    CupertinoIcons.square_arrow_right,
                    size: 17,
                    color: p.textSecondary,
                  ),
                )
              else
                FilledButton(
                  onPressed: onLogin,
                  style: FilledButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('登录', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
