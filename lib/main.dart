import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/legacy.dart';

import 'core/system/system_fonts.dart';
import 'providers/settings_provider.dart';
import 'theme/apple_music_theme.dart';
import 'theme/phone_text_scale.dart';
import 'ui/shell/desktop_shell.dart';
import 'ui/shell/mobile_shell.dart';

class _MusicHttpOverrides extends HttpOverrides {
  static const String _chromeUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.userAgent = _chromeUserAgent;
    return client;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _MusicHttpOverrides();
  MediaKit.ensureInitialized();
  // Usually there before the first frame. If not, the text changes over later.
  await SystemFonts.load()
      .timeout(const Duration(milliseconds: 350), onTimeout: () {});

  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(1240, 800),
      minimumSize: Size(940, 620),
      center: true,
      backgroundColor: AppleMusicColors.windowBg,
      titleBarStyle: TitleBarStyle.hidden,
      title: 'Lumen Music',
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
      await windowManager.setPreventClose(true);
    });
  }

  runApp(const ProviderScope(child: LumenMusicApp()));
}

class LumenMusicApp extends ConsumerWidget {
  const LumenMusicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Select only what the theme needs: settings also carry fast-changing
    // fields (sleep timer ticks, login status...) that must not rebuild the app.
    final (themeMode, accent) = ref.watch(
      settingsProvider.select(
        (s) => (s.themePreference.toThemeMode, s.accentColor),
      ),
    );

    return MaterialApp(
      title: 'Lumen Music',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: AppleMusicTheme.light(accent: accent),
      darkTheme: AppleMusicTheme.dark(accent: accent),
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        },
      ),
      // Around the navigator, so that dialogs and sheets are included.
      builder: (context, child) => PhoneTextScale(child: child!),
      home: LayoutBuilder(
        builder: (context, constraints) {
          if (Platform.isAndroid ||
              Platform.isIOS ||
              constraints.maxWidth < 720) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppleMusicTheme.systemBars(Theme.of(context).brightness),
              child: const MobileShell(),
            );
          }
          return const DesktopShell();
        },
      ),
    );
  }
}
