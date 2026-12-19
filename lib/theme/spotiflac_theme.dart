import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:spotiflac/models/theme_settings.dart';
import 'package:spotiflac/theme/app_tokens.dart';

/// Flutter counterpart of SpotiFLAC's iPhone visual system. Reference values come
/// from AccentColor.colorset, Components.swift, PlayerViews.swift and Motion.md
/// in the SpotiFLAC project; keep this palette independent of wallpaper colors.
@immutable
class SpotiFLACTheme extends ThemeExtension<SpotiFLACTheme> {
  const SpotiFLACTheme({
    this.chromeSurface,
    this.accent = SpotiFLACAccent.red,
    this.useSystemFont = false,
    this.fontFamily,
    this.glassClarity = kDefaultSpotiFLACGlassClarity,
    this.glassOutlines = true,
    this.vitrineStyle = false,
  });

  final Color? chromeSurface;
  final SpotiFLACAccent accent;
  final bool useSystemFont;
  final String? fontFamily;
  final double glassClarity;
  final bool glassOutlines;
  final bool vitrineStyle;

  static bool isVitrineOf(BuildContext context) =>
      Theme.of(context).extension<SpotiFLACTheme>()?.vitrineStyle ?? false;

  static double glassClarityOf(BuildContext context) =>
      Theme.of(context).extension<SpotiFLACTheme>()?.glassClarity ??
      kDefaultSpotiFLACGlassClarity;

  static bool glassOutlinesOf(BuildContext context) =>
      Theme.of(context).extension<SpotiFLACTheme>()?.glassOutlines ?? true;

  /// A single translucent fill for controls inside an existing glass surface.
  static Color controlFill(BuildContext context, {bool enabled = true}) {
    final theme = Theme.of(context);
    return theme.colorScheme.onSurface.withValues(
      alpha: !enabled
          ? 0.04
          : theme.brightness == Brightness.dark
          ? 0.10
          : 0.07,
    );
  }

  /// Separators blend with their group, keeping definition on pages and sheets.
  static Color metadataDividerColor(BuildContext context) {
    final theme = Theme.of(context);
    return theme.colorScheme.onSurface.withValues(
      alpha: theme.brightness == Brightness.dark ? 0.14 : 0.17,
    );
  }

  static double chromeOpacity(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.extension<SpotiFLACTheme>()?.chromeSurface != null) return 0.36;
    // Light glass needs more fill to keep dark subtitles readable over black.
    return theme.brightness == Brightness.dark ? 0.60 : 0.70;
  }

  static double navigationOpacity(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.extension<SpotiFLACTheme>()?.chromeSurface != null) return 0.24;
    return theme.brightness == Brightness.dark ? 0.36 : 0.49;
  }

  static const lightAccent = Color.fromRGBO(204, 46, 51, 1);
  // iOS dark systemRed: accent text stays readable on #1C1C1E cells.
  static const darkAccent = Color.fromRGBO(255, 69, 58, 1);
  static const spotifyGreen = Color(0xff1ed760);

  static Color accentColor(SpotiFLACAccent accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final color = switch (accent) {
      SpotiFLACAccent.red => const CupertinoDynamicColor.withBrightness(
        color: lightAccent,
        darkColor: darkAccent,
      ),
      SpotiFLACAccent.orange => CupertinoColors.systemOrange,
      SpotiFLACAccent.green => CupertinoColors.systemGreen,
      SpotiFLACAccent.teal => CupertinoColors.systemTeal,
      SpotiFLACAccent.blue => CupertinoColors.systemBlue,
      SpotiFLACAccent.purple => CupertinoColors.systemPurple,
      SpotiFLACAccent.pink => CupertinoColors.systemPink,
    };
    // Accents also label links and small controls on white surfaces.
    if (!dark && accent == SpotiFLACAccent.green) {
      return const Color(0xff24863d);
    }
    return dark ? color.darkColor : color.highContrastColor;
  }

  static final tokens = AppTokens.standard.copyWith(
    radiusBadge: 5,
    radiusThumb: 6,
    radiusCover: 10,
    radiusControl: 12,
    radiusCard: 12,
    radiusSheet: 32,
    coverMini: 38,
    headerExpandedTitleSize: 34,
    headerCollapsedTitleSize: 17,
    motionFast: const Duration(milliseconds: 180),
    motionMedium: const Duration(milliseconds: 220),
    motionSlow: const Duration(milliseconds: 380),
    rowPaddingH: 16,
    rowPaddingV: 10,
    rowPaddingVCompact: 8,
    rowIconGap: 12,
    rowIconDividerIndent: 52,
    rowChevronSize: 18,
    rowMinHeight: 28,
    trackRowPaddingV: 12,
    headerSubtitleSize: 20,
    lyricsLineHeight: 1.3,
    lyricsLinePaddingV: 16,
    playerControlGap: 12,
    dialogInsetH: 24,
  );

  // Theme construction includes seeded color generation and typography. Reuse
  // identical themes across routes; bound artwork-derived variants so browsing
  // many artists cannot grow the cache indefinitely. Platform is part of the
  // key because it controls fonts and route transitions.
  static final _themeCache =
      <
        (
          TargetPlatform,
          Brightness,
          Color?,
          SpotiFLACAccent,
          bool,
          String?,
          bool,
        ),
        ThemeData
      >{};

  static ThemeData build(
    Brightness brightness, {
    Color? chromeSurface,
    SpotiFLACAccent accent = SpotiFLACAccent.red,
    bool useSystemFont = false,
    String? fontFamily,
    double glassClarity = kDefaultSpotiFLACGlassClarity,
    bool glassOutlines = true,
    bool vitrineStyle = false,
  }) {
    final key = (
      defaultTargetPlatform,
      brightness,
      chromeSurface,
      accent,
      useSystemFont,
      fontFamily,
      vitrineStyle,
    );
    final cached = _themeCache.remove(key);
    if (cached != null) {
      _themeCache[key] = cached;
      return _withGlassPreferences(cached, glassClarity, glassOutlines);
    }
    final theme = _build(
      brightness,
      chromeSurface: chromeSurface,
      selectedAccent: accent,
      useSystemFont: useSystemFont,
      fontFamily: fontFamily,
      vitrineStyle: vitrineStyle,
    );
    if (_themeCache.length >= 16) {
      _themeCache.remove(_themeCache.keys.first);
    }
    _themeCache[key] = theme;
    return _withGlassPreferences(theme, glassClarity, glassOutlines);
  }

  // Moving the clarity slider only changes the material, not typography or
  // seeded colors. Keep the expensive base theme cached independently.
  static ThemeData _withGlassPreferences(
    ThemeData theme,
    double value,
    bool outlines,
  ) {
    final clarity = normalizeSpotiFLACGlassClarity(value);
    final preferences = theme.extension<SpotiFLACTheme>()!;
    if (preferences.glassClarity == clarity &&
        preferences.glassOutlines == outlines) {
      return theme;
    }
    return theme.copyWith(
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is SpotiFLACTheme)
            extension.copyWith(glassClarity: clarity, glassOutlines: outlines)
          else
            extension,
      ],
    );
  }

  /// Rebuild local surfaces without losing the user's SpotiFLAC preferences.
  static ThemeData fromContext(
    BuildContext context, {
    Brightness? brightness,
    Color? chromeSurface,
  }) {
    final theme = Theme.of(context);
    final preferences = theme.extension<SpotiFLACTheme>();
    return build(
      brightness ?? theme.brightness,
      chromeSurface: chromeSurface,
      accent: preferences?.accent ?? SpotiFLACAccent.red,
      useSystemFont: preferences?.useSystemFont ?? false,
      fontFamily: preferences?.fontFamily,
      glassClarity: preferences?.glassClarity ?? kDefaultSpotiFLACGlassClarity,
      glassOutlines: preferences?.glassOutlines ?? true,
      vitrineStyle: preferences?.vitrineStyle ?? false,
    );
  }

  static ThemeData _build(
    Brightness brightness, {
    Color? chromeSurface,
    required SpotiFLACAccent selectedAccent,
    required bool useSystemFont,
    String? fontFamily,
    bool vitrineStyle = false,
  }) {
    final dark = brightness == Brightness.dark;
    final accent = vitrineStyle
        ? spotifyGreen
        : accentColor(selectedAccent, brightness);
    final foreground = dark ? Colors.white : Colors.black;
    final surface = vitrineStyle
        ? (dark ? const Color(0xff121212) : const Color(0xfff7f7f7))
        : (dark ? Colors.black : Colors.white);
    final grouped = vitrineStyle
        ? (dark ? const Color(0xff181818) : const Color(0xffffffff))
        : (dark ? const Color(0xff1c1c1e) : const Color(0xfff2f2f7));
    final secondary = vitrineStyle
        ? (dark ? const Color(0xffb3b3b3) : const Color(0xff6a6a6a))
        : (dark ? const Color(0xff98989f) : const Color(0xff6c6c70));
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: accent.computeLuminance() < 0.179
              ? Colors.white
              : Colors.black,
          primaryContainer: grouped,
          onPrimaryContainer: accent,
          secondary: accent,
          onSecondary: Colors.white,
          secondaryContainer: grouped,
          onSecondaryContainer: foreground,
          surface: surface,
          onSurface: foreground,
          surfaceContainerLowest: surface,
          surfaceContainerLow: grouped,
          surfaceContainer: grouped,
          surfaceContainerHigh: chromeSurface == null
              ? (vitrineStyle
                    ? (dark ? const Color(0xff282828) : const Color(0xffeeeeee))
                    : (dark ? const Color(0xff2c2c2e) : grouped))
              : Color.lerp(chromeSurface, Colors.black, 0.16),
          surfaceContainerHighest: vitrineStyle
              ? (dark ? const Color(0xff333333) : const Color(0xffe5e5e5))
              : (dark ? const Color(0xff3a3a3c) : const Color(0xffe5e5ea)),
          onSurfaceVariant: secondary,
          outline: secondary,
          outlineVariant: dark
              ? const Color(0xff38383a)
              : const Color(0xffc6c6c8),
          surfaceTint: Colors.transparent,
        );
    // Cupertino's font proxies resolve to SF on Apple and the platform fallback
    // elsewhere. Inter remains the default on other platforms unless opted out.
    final apple =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    final type = CupertinoThemeData(brightness: brightness).textTheme;
    final text = type.textStyle.copyWith(
      inherit: true,
      color: foreground,
      fontFamily:
          fontFamily ??
          (vitrineStyle && !useSystemFont
              ? 'Inter'
              : (apple || useSystemFont ? type.textStyle.fontFamily : 'Inter')),
    );
    final display = type.navLargeTitleTextStyle.copyWith(
      inherit: true,
      color: foreground,
      fontFamily:
          fontFamily ??
          (vitrineStyle && !useSystemFont
              ? 'Inter'
              : (apple || useSystemFont
                    ? type.navLargeTitleTextStyle.fontFamily
                    : 'Inter')),
    );
    // Supply complete styles: replacing a Material role with a bare TextStyle
    // loses its system family and retains Material tracking in other roles.
    final typography = TextTheme(
      displayLarge: display.copyWith(fontSize: 57),
      displayMedium: display.copyWith(fontSize: 45),
      displaySmall: display.copyWith(fontSize: 36),
      headlineLarge: display,
      headlineMedium: display.copyWith(fontSize: 28, letterSpacing: 0.36),
      headlineSmall: display.copyWith(fontSize: 22, letterSpacing: 0.35),
      titleLarge: display.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.38,
      ),
      titleMedium: text.copyWith(fontWeight: FontWeight.w500),
      titleSmall: text.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.23,
      ),
      bodyLarge: text,
      bodyMedium: text.copyWith(fontSize: 15, letterSpacing: -0.23),
      bodySmall: text.copyWith(
        fontSize: 13,
        letterSpacing: -0.08,
        color: secondary,
      ),
      labelLarge: text.copyWith(fontWeight: FontWeight.w600),
      labelMedium: text.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.08,
      ),
      labelSmall: text.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.24,
        color: secondary,
      ),
    );
    final themeTokens = vitrineStyle
        ? tokens.copyWith(
            radiusBadge: 4,
            radiusThumb: 4,
            radiusCover: 6,
            radiusControl: 8,
            radiusCard: 8,
            radiusSheet: 16,
            headerExpandedTitleSize: 30,
            headerCollapsedTitleSize: 19,
            rowPaddingH: 16,
            rowPaddingV: 8,
            rowPaddingVCompact: 6,
            rowIconGap: 10,
            trackRowPaddingV: 8,
            playerControlGap: 14,
          )
        : tokens;
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      fontFamily: text.fontFamily,
      splashFactory: NoSplash.splashFactory,
      extensions: <ThemeExtension<dynamic>>[
        SpotiFLACTheme(
          chromeSurface: chromeSurface,
          accent: selectedAccent,
          useSystemFont: useSystemFont,
          fontFamily: fontFamily,
          vitrineStyle: vitrineStyle,
        ),
        themeTokens,
      ],
    );
    final controlRadius = vitrineStyle ? 8.0 : 12.0;
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(controlRadius),
    );
    return base.copyWith(
      textTheme: typography,
      primaryTextTheme: typography.apply(
        bodyColor: scheme.onPrimary,
        displayColor: scheme.onPrimary,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: accent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: text.copyWith(fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: grouped,
        elevation: 0,
        shape: controlShape,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 0.5,
        space: 0.5,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: accent,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        shape: controlShape,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: controlShape,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: controlShape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: controlShape),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: grouped,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide.none,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: grouped,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 640),
        shape: themeTokens.sheetShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: grouped,
        shape: controlShape,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.surfaceContainerHigh,
        contentTextStyle: text.copyWith(fontSize: 15, color: foreground),
        actionTextColor: accent,
        disabledActionTextColor: secondary,
        closeIconColor: foreground,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
    );
  }

  @override
  SpotiFLACTheme copyWith({
    Color? chromeSurface,
    SpotiFLACAccent? accent,
    bool? useSystemFont,
    String? fontFamily,
    double? glassClarity,
    bool? glassOutlines,
    bool? vitrineStyle,
  }) => SpotiFLACTheme(
    chromeSurface: chromeSurface ?? this.chromeSurface,
    accent: accent ?? this.accent,
    useSystemFont: useSystemFont ?? this.useSystemFont,
    fontFamily: fontFamily ?? this.fontFamily,
    glassClarity: glassClarity ?? this.glassClarity,
    glassOutlines: glassOutlines ?? this.glassOutlines,
    vitrineStyle: vitrineStyle ?? this.vitrineStyle,
  );

  @override
  SpotiFLACTheme lerp(covariant SpotiFLACTheme? other, double t) =>
      SpotiFLACTheme(
        chromeSurface: Color.lerp(chromeSurface, other?.chromeSurface, t),
        accent: t < 0.5 ? accent : other?.accent ?? accent,
        fontFamily: t < 0.5 ? fontFamily : other?.fontFamily,
        useSystemFont: t < 0.5
            ? useSystemFont
            : other?.useSystemFont ?? useSystemFont,
        glassClarity:
            glassClarity +
            ((other?.glassClarity ?? glassClarity) - glassClarity) * t,
        glassOutlines: t < 0.5
            ? glassOutlines
            : other?.glassOutlines ?? glassOutlines,
        vitrineStyle: t < 0.5
            ? vitrineStyle
            : other?.vitrineStyle ?? vitrineStyle,
      );
}

extension SpotiFLACThemeContext on BuildContext {
  bool get isSpotiFLAC => Theme.of(this).extension<SpotiFLACTheme>() != null;
  bool get isVitrineStyle => SpotiFLACTheme.isVitrineOf(this);
}

/// Settings uses iOS's inset grouped surfaces while the music library keeps
/// its artwork-led, plain background.
class SpotiFLACSettingsTheme extends StatelessWidget {
  const SpotiFLACSettingsTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.isSpotiFLAC) return child;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final background = context.isVitrineStyle
        ? (dark ? const Color(0xff121212) : const Color(0xfff7f7f7))
        : (dark ? Colors.black : const Color(0xfff2f2f7));
    final group = context.isVitrineStyle
        ? (dark ? const Color(0xff181818) : Colors.white)
        : (dark ? const Color(0xff1c1c1e) : Colors.white);
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: background,
        extensions: [
          for (final extension in theme.extensions.values)
            if (extension is AppTokens)
              extension.copyWith(
                radiusCard: context.isVitrineStyle ? 8 : 24,
              )
            else
              extension,
        ],
        colorScheme: theme.colorScheme.copyWith(
          surface: background,
          surfaceContainer: group,
          surfaceContainerLow: group,
          surfaceContainerHigh: context.isVitrineStyle && dark
              ? const Color(0xff282828)
              : theme.colorScheme.surfaceContainerHigh,
        ),
        appBarTheme: theme.appBarTheme.copyWith(backgroundColor: background),
      ),
      child: ColoredBox(color: background, child: child),
    );
  }
}
