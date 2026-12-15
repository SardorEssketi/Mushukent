import 'package:flutter/material.dart';

import 'app_design_tokens.dart';

/// Material theme for design direction B with the warmth pass «Соседи».
/// Screens read colours and text styles from here; see
/// `docs/design/DESIGN_SYSTEM.md` for the role mapping.
class AppTheme {
  /// Body text, captions, form fields.
  static const fontFamily = 'Onest';

  /// Titles, numbers, buttons, chips and tab labels: the rounded Nunito
  /// (bundled with the Uzbek apostrophes narrowed, see
  /// `frontend/tool/patch_nunito.py`).
  static const displayFamily = 'Nunito';

  /// Font size of a field's persistent label before Material's 0.75 scale
  /// for floated labels: it is drawn at about 13 px.
  static const floatingLabelFontSize = 17.0;

  static ThemeData get light => _build(_lightScheme, AppColors.light);
  static ThemeData get dark => _build(_darkScheme, AppColors.dark);

  // Role mapping: primary is Ink (primary buttons, selected chips, links);
  // the secondary container is the tonal Surface fill; tertiary carries the
  // amber "needs help" tone; error is the AA-safe red for text and fills.
  // The orange accent is not a scheme role: it lives in [AppColors].
  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppPalette.ink,
    onPrimary: Colors.white,
    primaryContainer: AppPalette.surface,
    onPrimaryContainer: AppPalette.ink,
    secondary: AppPalette.ink2,
    onSecondary: Colors.white,
    secondaryContainer: AppPalette.surface,
    onSecondaryContainer: AppPalette.ink,
    tertiary: AppPalette.helpText,
    onTertiary: Colors.white,
    tertiaryContainer: AppPalette.helpTint,
    onTertiaryContainer: AppPalette.helpText,
    error: AppPalette.lostText,
    onError: Colors.white,
    errorContainer: AppPalette.lostTint,
    onErrorContainer: AppPalette.lostText,
    surface: AppPalette.paper,
    onSurface: AppPalette.ink,
    surfaceContainerLowest: AppPalette.paper,
    surfaceContainerLow: Color(0xFFFBF6EE),
    surfaceContainer: AppPalette.surface,
    surfaceContainerHigh: AppPalette.line,
    surfaceContainerHighest: Color(0xFFE9DFD0),
    onSurfaceVariant: AppPalette.muted,
    outline: Color(0xFF8F8276),
    outlineVariant: AppPalette.line,
    shadow: Color(0xFF000000),
    scrim: Color(0x66000000),
    inverseSurface: AppPalette.ink,
    onInverseSurface: Colors.white,
    inversePrimary: AppPalette.darkText,
  );

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppPalette.darkText,
    onPrimary: AppPalette.ink,
    primaryContainer: AppPalette.darkSurface,
    onPrimaryContainer: AppPalette.darkText,
    secondary: Color(0xFFE6DCD1),
    onSecondary: AppPalette.ink,
    secondaryContainer: AppPalette.darkSurface,
    onSecondaryContainer: AppPalette.darkText,
    tertiary: Color(0xFFF7C464),
    onTertiary: AppPalette.ink,
    tertiaryContainer: Color(0xFF2A2110),
    onTertiaryContainer: Color(0xFFF7C464),
    error: Color(0xFFFF8A7A),
    onError: AppPalette.ink,
    errorContainer: Color(0xFF2A1614),
    onErrorContainer: Color(0xFFFF8A7A),
    surface: AppPalette.darkBackground,
    onSurface: AppPalette.darkText,
    surfaceContainerLowest: AppPalette.darkBackground,
    surfaceContainerLow: Color(0xFF1D1713),
    surfaceContainer: AppPalette.darkSurface,
    surfaceContainerHigh: AppPalette.darkLine,
    surfaceContainerHighest: Color(0xFF46392F),
    onSurfaceVariant: AppPalette.darkMuted,
    outline: Color(0xFF7A6C60),
    outlineVariant: AppPalette.darkLine,
    shadow: Color(0xFF000000),
    scrim: Color(0x99000000),
    inverseSurface: AppPalette.darkText,
    onInverseSurface: AppPalette.ink,
    inversePrimary: AppPalette.ink,
  );

  /// Type scale on the Material roles:
  /// Display 34 (displaySmall), Title 22 (headlineSmall), Headline 17
  /// (titleMedium), Body 15 (bodyMedium), Label 14 (labelLarge), Caption 13
  /// (bodySmall, muted), Micro 11 (labelSmall, muted). The other roles are
  /// in-between steps for existing call sites.
  ///
  /// Display, headline, title and label roles are Nunito (titles, numbers,
  /// buttons, chips, tab labels); body roles stay Onest.
  static TextTheme _textTheme(ColorScheme c) {
    TextStyle s(
      double size,
      FontWeight w, {
      double h = 1.3,
      double spacing = 0,
      Color? color,
      String family = fontFamily,
    }) =>
        TextStyle(
          fontFamily: family,
          fontSize: size,
          fontWeight: w,
          height: h,
          letterSpacing: spacing,
          color: color ?? c.onSurface,
        );
    TextStyle n(
      double size,
      FontWeight w, {
      double h = 1.25,
      double spacing = 0,
      Color? color,
    }) =>
        s(size, w, h: h, spacing: spacing, color: color, family: displayFamily);
    return TextTheme(
      displaySmall: n(34, FontWeight.w900, h: 1.1, spacing: -0.6),
      headlineMedium: n(28, FontWeight.w900, h: 1.15, spacing: -0.4),
      headlineSmall: n(22, FontWeight.w800, h: 1.2, spacing: -0.2),
      titleLarge: n(20, FontWeight.w800, h: 1.25, spacing: -0.2),
      titleMedium: n(17, FontWeight.w800),
      titleSmall: n(15, FontWeight.w800),
      bodyLarge: s(16, FontWeight.w400, h: 1.5),
      bodyMedium: s(15, FontWeight.w400, h: 1.45),
      bodySmall: s(13, FontWeight.w400, h: 1.35, color: c.onSurfaceVariant),
      labelLarge: n(14, FontWeight.w700),
      labelMedium: n(12, FontWeight.w700),
      labelSmall: n(11, FontWeight.w700, color: c.onSurfaceVariant),
    );
  }

  static ThemeData _build(ColorScheme c, AppColors colors) {
    final text = _textTheme(c);
    final buttonText =
        text.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w800);
    OutlineInputBorder border(Color color, [double width = 0]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: width == 0
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: c,
      extensions: [colors],
      fontFamily: fontFamily,
      textTheme: text,
      scaffoldBackgroundColor: c.surfaceContainerLowest,
      canvasColor: c.surface,
      visualDensity: VisualDensity.standard,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: c.surfaceContainerLowest,
        foregroundColor: c.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleMedium,
        iconTheme: IconThemeData(color: c.onSurface, size: AppSizes.icon),
        actionsIconTheme:
            IconThemeData(color: c.onSurface, size: AppSizes.icon),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceContainer,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: border(c.outlineVariant),
        enabledBorder: border(c.outlineVariant),
        disabledBorder: border(c.outlineVariant),
        focusedBorder: border(c.primary, 1.5),
        errorBorder: border(c.error, 1.5),
        focusedErrorBorder: border(c.error, 2),
        // One form-field rule: a `labelText` is a persistent label, always in
        // its floated place over the field's top edge, never a placeholder
        // that disappears while typing. A field with only a `hintText` just
        // shows the hint. See `appFieldCounter` for how a field is written.
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: text.bodyMedium?.copyWith(color: c.onSurfaceVariant),
        // Drawn at 0.75 of its size by Material: 17 gives the 13 px Caption.
        // Muted; ink while the field is focused, the error tone on an error.
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            fontFamily: fontFamily,
            fontSize: floatingLabelFontSize,
            fontWeight: FontWeight.w500,
            height: 1.3,
            color: states.contains(WidgetState.error)
                ? c.error
                : states.contains(WidgetState.focused)
                    ? c.onSurface
                    : c.onSurfaceVariant,
          ),
        ),
        hintStyle: text.bodyMedium?.copyWith(color: c.onSurfaceVariant),
        helperStyle: text.bodySmall,
        errorStyle: text.bodySmall?.copyWith(color: c.error),
        prefixIconColor: c.onSurfaceVariant,
        suffixIconColor: c.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, AppSizes.button),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          textStyle: buttonText,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(48, AppSizes.button),
          textStyle: buttonText,
          backgroundColor: c.secondaryContainer,
          foregroundColor: c.onSecondaryContainer,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, AppSizes.button),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          textStyle: buttonText,
          foregroundColor: c.onSurface,
          side: BorderSide(color: c.onSurface, width: 1.5),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.onSurface,
          minimumSize: const Size(48, 48),
          textStyle: text.labelLarge,
          shape: const StadiumBorder(),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.onSurface,
          minimumSize: const Size(48, 48),
        ),
      ),
      iconTheme: IconThemeData(color: c.onSurface, size: AppSizes.icon),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        showCheckmark: false,
        elevation: 0,
        pressElevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        labelStyle: text.labelLarge?.copyWith(
          height: 1.25,
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? c.onPrimary
                : c.onSurface,
          ),
        ),
        secondaryLabelStyle: text.labelLarge?.copyWith(
          height: 1.25,
          color: c.onPrimary,
        ),
        iconTheme: IconThemeData(
          size: 18,
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? c.onPrimary
                : c.onSurface,
          ),
        ),
        backgroundColor: c.surfaceContainer,
        selectedColor: c.primary,
        disabledColor: c.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        checkmarkColor: c.onPrimary,
        deleteIconColor: c.onSurfaceVariant,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: text.labelLarge,
          backgroundColor: c.surfaceContainer,
          foregroundColor: c.onSurface,
          selectedBackgroundColor: c.primary,
          selectedForegroundColor: c.onPrimary,
          side: BorderSide(color: c.surfaceContainer),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: text.labelLarge?.copyWith(fontSize: 15),
        extendedPadding: const EdgeInsets.symmetric(horizontal: 20),
        shape: const StadiumBorder(),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        height: AppSizes.bottomBar,
        // «Соседи»: an apricot pill behind the active tab's icon.
        indicatorColor: colors.activePill,
        indicatorShape: const StadiumBorder(),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        // The default label padding made "Leaderboard" wrap on 360 dp wide phones.
        labelPadding: EdgeInsets.zero,
        // Nunito 12: 800 on the active tab, 700 on the others.
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? text.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: c.onSurface,
                )
              : text.labelMedium?.copyWith(color: c.onSurfaceVariant),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: AppSizes.icon,
            color: states.contains(WidgetState.selected)
                ? c.onSurface
                : c.onSurfaceVariant,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surface,
        elevation: 0,
        indicatorColor: colors.activePill,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme:
            IconThemeData(color: c.onSurface, size: AppSizes.icon),
        unselectedIconTheme:
            IconThemeData(color: c.onSurfaceVariant, size: AppSizes.icon),
        selectedLabelTextStyle:
            text.labelLarge?.copyWith(fontWeight: FontWeight.w800),
        unselectedLabelTextStyle:
            text.labelLarge?.copyWith(color: c.onSurfaceVariant),
      ),
      tabBarTheme: TabBarThemeData(
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: c.onSurface, width: 2),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: c.outlineVariant,
        dividerHeight: 1,
        labelColor: c.onSurface,
        unselectedLabelColor: c.onSurfaceVariant,
        labelStyle: text.labelLarge,
        unselectedLabelStyle:
            text.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.surfaceContainerHighest,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: colors.bodyText),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.dialog),
          side: c.brightness == Brightness.dark
              ? BorderSide(color: c.outlineVariant)
              : BorderSide.none,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: c.shadow.withValues(alpha: 0.4),
        textStyle: text.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: c.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.onInverseSurface),
        actionTextColor: c.onInverseSurface,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        iconColor: c.onSurface,
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
        subtitleTextStyle: text.bodySmall,
      ),
      dividerTheme: DividerThemeData(
        color: c.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.surfaceContainer,
      ),
      focusColor: c.primary.withValues(alpha: 0.12),
    );
  }
}
