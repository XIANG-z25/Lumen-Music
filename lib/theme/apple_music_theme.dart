import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/system/system_fonts.dart';

/// Backward-compatible static fallback constants while migrating to [ThemePalette].
class AppleMusicColors {
  AppleMusicColors._();

  static const Color accent = Color(0xFFF8566C);
  static const Color accentSoft = Color(0xFFFF375F);

  static const Color windowBg = Color(0xFF1A1A1C);
  static const Color sidebarBg = Color(0xFF232326);
  static const Color topBarBg = Color(0xFF212124);
  static const Color surfaceCard = Color(0xFF2C2C30);
  static const Color surfaceElevated = Color(0xFF343439);
  static const Color lcdBg = Color(0xFF2E2E32);

  static const Color textPrimary = Color(0xFFF5F5F7);
  static const Color textSecondary = Color(0xFFA1A1A6);
  static const Color textTertiary = Color(0xFF6E6E73);
  static const Color divider = Color(0x14FFFFFF);
}

class ThemePalette extends ThemeExtension<ThemePalette> {
  final bool isDark;
  final Color accent;
  final Color accentSoft;
  final Color windowBg;
  final Color sidebarBg;
  final Color topBarBg;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color lcdBg;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color divider;
  final Color hoverBg;
  final Color zebraBg;
  final Color inputBg;

  const ThemePalette({
    required this.isDark,
    required this.accent,
    required this.accentSoft,
    required this.windowBg,
    required this.sidebarBg,
    required this.topBarBg,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.lcdBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.divider,
    required this.hoverBg,
    required this.zebraBg,
    required this.inputBg,
  });

  static final bool _isPhone = Platform.isAndroid || Platform.isIOS;

  /// Neighbour of [accent] on the colour wheel, for gradients.
  Color get accentShift {
    final hsl = HSLColor.fromColor(accent);
    return hsl
        .withHue((hsl.hue + 28) % 360)
        .withLightness((hsl.lightness + 0.03).clamp(0.0, 0.72))
        .toColor();
  }

  /// Fill of the one main action on a page.
  LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [accent, accentShift],
      );

  /// Edge of filled boxes. On phones the fill alone sets them apart.
  Color get outline => _isPhone ? const Color(0x00000000) : divider;

  /// Floating bars above scrolling content. Almost opaque instead of blurred,
  /// see `AdaptiveFrostedBlur.persistent`.
  Color get barBg =>
      isDark ? const Color(0xF51D1B24) : const Color(0xF7FFFFFF);

  /// Hairline that lifts a floating bar off the page behind it.
  Color get barEdge =>
      isDark ? const Color(0x1FFFFFFF) : const Color(0x14191727);

  /// Dialogs and short messages, with white text in both themes.
  static const Color ink = Color(0xFF282531);

  factory ThemePalette.dark(Color accent) {
    final soft = Color.lerp(accent, Colors.white, 0.16)!;
    if (Platform.isAndroid || Platform.isIOS) {
      // Black pixels of an OLED screen are off and use no power.
      return ThemePalette(
        isDark: true,
        accent: accent,
        accentSoft: soft,
        windowBg: const Color(0xFF000000),
        sidebarBg: const Color(0xFF15141A),
        topBarBg: const Color(0xFF1D1B24),
        surfaceCard: const Color(0xFF17161D),
        surfaceElevated: const Color(0xFF272530),
        lcdBg: const Color(0xFF17161D),
        textPrimary: const Color(0xFFF7F5FA),
        textSecondary: const Color(0xFFA5A1B0),
        textTertiary: const Color(0xFF737080),
        divider: const Color(0x14FFFFFF),
        hoverBg: const Color(0x14FFFFFF),
        zebraBg: const Color(0x00000000),
        inputBg: const Color(0xFF17161D),
      );
    }
    return ThemePalette(
      isDark: true,
      accent: accent,
      accentSoft: soft,
      windowBg: const Color(0xFF1A1A1C),
      sidebarBg: const Color(0xFF232326),
      topBarBg: const Color(0xFF212124),
      surfaceCard: const Color(0xFF2C2C30),
      surfaceElevated: const Color(0xFF343439),
      lcdBg: const Color(0xFF2E2E32),
      textPrimary: const Color(0xFFF5F5F7),
      textSecondary: const Color(0xFFA1A1A6),
      textTertiary: const Color(0xFF6E6E73),
      divider: const Color(0x14FFFFFF),
      hoverBg: const Color(0x14FFFFFF),
      zebraBg: const Color(0x06FFFFFF),
      inputBg: const Color(0xBF1A1A1C),
    );
  }

  factory ThemePalette.light(Color accent) {
    final soft = Color.lerp(accent, Colors.white, 0.18)!;
    if (Platform.isAndroid || Platform.isIOS) {
      return ThemePalette(
        isDark: false,
        accent: accent,
        accentSoft: soft,
        windowBg: const Color(0xFFF7F6FA),
        sidebarBg: const Color(0xFFFFFFFF),
        topBarBg: const Color(0xFFFFFFFF),
        surfaceCard: const Color(0xFFFFFFFF),
        surfaceElevated: const Color(0xFFEAE8F0),
        lcdBg: const Color(0xFFFFFFFF),
        textPrimary: const Color(0xFF19171F),
        textSecondary: const Color(0xFF6A6676),
        textTertiary: const Color(0xFF9B97A7),
        divider: const Color(0x12191727),
        hoverBg: const Color(0x0D191727),
        zebraBg: const Color(0x00000000),
        inputBg: const Color(0xFFFFFFFF),
      );
    }
    return ThemePalette(
      isDark: false,
      accent: accent,
      accentSoft: soft,
      windowBg: const Color(0xFFFFFFFF),
      sidebarBg: const Color(0xFFF4F4F6),
      topBarBg: const Color(0xFFFAFAFC),
      surfaceCard: const Color(0xFFF2F2F7),
      surfaceElevated: const Color(0xFFE5E5EA),
      lcdBg: const Color(0xFFEEEEF3),
      textPrimary: const Color(0xFF1D1D1F),
      textSecondary: const Color(0xFF636366),
      textTertiary: const Color(0xFF98989D),
      divider: const Color(0x18000000),
      hoverBg: const Color(0x0D000000),
      zebraBg: const Color(0x06000000),
      inputBg: const Color(0xFFFFFFFF),
    );
  }

  @override
  ThemePalette copyWith({
    bool? isDark,
    Color? accent,
    Color? accentSoft,
    Color? windowBg,
    Color? sidebarBg,
    Color? topBarBg,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? lcdBg,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? divider,
    Color? hoverBg,
    Color? zebraBg,
    Color? inputBg,
  }) {
    return ThemePalette(
      isDark: isDark ?? this.isDark,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      windowBg: windowBg ?? this.windowBg,
      sidebarBg: sidebarBg ?? this.sidebarBg,
      topBarBg: topBarBg ?? this.topBarBg,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      lcdBg: lcdBg ?? this.lcdBg,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      divider: divider ?? this.divider,
      hoverBg: hoverBg ?? this.hoverBg,
      zebraBg: zebraBg ?? this.zebraBg,
      inputBg: inputBg ?? this.inputBg,
    );
  }

  @override
  ThemePalette lerp(ThemeExtension<ThemePalette>? other, double t) {
    if (other is! ThemePalette) return this;
    return ThemePalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      windowBg: Color.lerp(windowBg, other.windowBg, t)!,
      sidebarBg: Color.lerp(sidebarBg, other.sidebarBg, t)!,
      topBarBg: Color.lerp(topBarBg, other.topBarBg, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      lcdBg: Color.lerp(lcdBg, other.lcdBg, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      hoverBg: Color.lerp(hoverBg, other.hoverBg, t)!,
      zebraBg: Color.lerp(zebraBg, other.zebraBg, t)!,
      inputBg: Color.lerp(inputBg, other.inputBg, t)!,
    );
  }
}

extension ThemePaletteContext on BuildContext {
  ThemePalette get palette =>
      Theme.of(this).extension<ThemePalette>() ??
      ThemePalette.dark(AppleMusicColors.accent);
}

class AppleMusicTheme {
  AppleMusicTheme._();

  /// Bars that let the page show through, with icons readable on [background].
  static SystemUiOverlayStyle systemBars(Brightness background) {
    final icons =
        background == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: background,
      systemNavigationBarIconBrightness: icons,
    );
  }

  static ChipThemeData _chipTheme(ThemePalette p) => ChipThemeData(
        backgroundColor: p.textPrimary.withValues(alpha: p.isDark ? 0.10 : 0.06),
        selectedColor: p.accent,
        showCheckmark: false,
        side: BorderSide.none,
        shape: const StadiumBorder(),
      );

  static ThemeData dark({Color accent = AppleMusicColors.accent}) {
    final p = ThemePalette.dark(accent);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: p.windowBg,
      colorScheme: ColorScheme.dark(
        primary: p.accent,
        secondary: p.accentSoft,
        surface: p.surfaceCard,
        onPrimary: Colors.white,
        onSurface: p.textPrimary,
      ),
      fontFamily: Platform.isAndroid ? SystemFonts.latin : null,
      fontFamilyFallback: const [
        SystemFonts.chinese,
        'SF Pro Display',
        'PingFang SC',
        'Microsoft YaHei UI',
        'Segoe UI',
      ],
      dividerColor: p.divider,
      chipTheme: _chipTheme(p),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: ThemePalette.ink,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: WidgetStateProperty.all(false),
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(6),
        thumbColor: WidgetStateProperty.all(
          Colors.white.withValues(alpha: 0.18),
        ),
      ),
      extensions: [p],
    );
  }

  static ThemeData light({Color accent = AppleMusicColors.accent}) {
    final p = ThemePalette.light(accent);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: p.windowBg,
      colorScheme: ColorScheme.light(
        primary: p.accent,
        secondary: p.accentSoft,
        surface: p.surfaceCard,
        onPrimary: Colors.white,
        onSurface: p.textPrimary,
      ),
      fontFamily: Platform.isAndroid ? SystemFonts.latin : null,
      fontFamilyFallback: const [
        SystemFonts.chinese,
        'SF Pro Display',
        'PingFang SC',
        'Microsoft YaHei UI',
        'Segoe UI',
      ],
      dividerColor: p.divider,
      chipTheme: _chipTheme(p),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: ThemePalette.ink,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: WidgetStateProperty.all(false),
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(6),
        thumbColor: WidgetStateProperty.all(
          Colors.black.withValues(alpha: 0.2),
        ),
      ),
      extensions: [p],
    );
  }
}

String formatDuration(Duration d) {
  final totalSeconds = d.inSeconds;
  final minutes = (totalSeconds ~/ 60).toString();
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// Room at the end of a page on phones, so that its last row can be scrolled
/// clear of the floating player and tab bar.
const double kMobileBarsExtent = 172;

bool isMobileUi(BuildContext context) {
  return Platform.isAndroid ||
      Platform.isIOS ||
      MediaQuery.sizeOf(context).width < 720;
}

double responsiveHorizontalPadding(BuildContext context) {
  return MediaQuery.sizeOf(context).width < 600 ? 16.0 : 36.0;
}

double responsiveGridCardWidth(
  double availableWidth, {
  double desktopWidth = 178,
  double mobileSpacing = 14,
}) {
  if (availableWidth < 600) {
    final columns = availableWidth >= 480 ? 3 : 2;
    return ((availableWidth - mobileSpacing * (columns - 1)) / columns)
        .floorToDouble()
        .clamp(86.0, 232.0);
  }
  return desktopWidth;
}

double responsiveHorizontalCardWidth(
  double shelfWidth, {
  required bool isMobile,
  required double desktopWidth,
  double leftInset = 16.0,
  double mobileSpacing = 12.0,
  double visibleCount = 2.25,
}) {
  if (!isMobile) return desktopWidth;
  final usable = math.max(0.0, shelfWidth - leftInset);
  final gaps = visibleCount.floor() * mobileSpacing;
  return ((usable - gaps) / visibleCount).clamp(80.0, desktopWidth);
}

void showAppToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor: ThemePalette.ink,
        elevation: 4,
        behavior: SnackBarBehavior.floating,
        // Clear of the player and the tab bar.
        margin: isMobileUi(context)
            ? const EdgeInsets.fromLTRB(20, 0, 20, kMobileBarsExtent - 12)
            : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
}
