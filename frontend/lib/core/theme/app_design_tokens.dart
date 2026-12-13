import 'package:flutter/material.dart';

/// Mushukistan design tokens, direction B "Чистый город" (clean and modern).
///
/// Identity: white paper, near-black ink, one orange accent that is only ever a
/// fill (liked heart, "new" dot, the active Add button), and three status
/// colours that always come with a word or an icon, never colour alone.
/// The full system is described in `docs/design/DESIGN_SYSTEM.md`.
///
/// These are the raw values. Widgets read colours from the theme
/// (`Theme.of(context).colorScheme` and [AppColors.of]) so that the dark theme
/// works; use [AppPalette] directly only where there is no context.
class AppPalette {
  const AppPalette._();

  // Light neutrals.
  static const ink = Color(0xFF0F0F10);
  static const ink2 = Color(0xFF2B2B2E);
  static const muted = Color(0xFF6B6B70);
  static const line = Color(0xFFECECEE);
  static const surface = Color(0xFFF3F3F4);
  static const paper = Color(0xFFFFFFFF);

  // Dark neutrals.
  static const darkBackground = Color(0xFF0F0F10);
  static const darkSurface = Color(0xFF1F1F22);
  static const darkLine = Color(0xFF2A2A2E);
  static const darkText = Color(0xFFF5F5F6);
  static const darkMuted = Color(0xFFA0A0A8);

  // Accent: a fill only. [accentText] is the tone for the rare accent label.
  static const accent = Color(0xFFFF6A3D);
  static const accentText = Color(0xFFC2410C);
  static const accentTextDark = Color(0xFFFF9A75);

  // Status: solid fill, tint background, text on the tint.
  static const lost = Color(0xFFD92D20);
  static const lostTint = Color(0xFFFFF1EF);
  static const lostText = Color(0xFFB42318);
  static const help = Color(0xFFF5A524);
  static const helpTint = Color(0xFFFFF6E0);
  static const helpText = Color(0xFF8A5A00);
  static const home = Color(0xFF0E9F6E);
  static const homeTint = Color(0xFFE8F7F0);
  static const homeText = Color(0xFF067647);

  /// Places on the map (vets, shops, pharmacies): quiet grey dots.
  static const placeDot = Color(0xFFA3A3A8);

  // Names from the previous palette, kept only until every screen reads
  // [AppColors]. Do not use them in new code.
  static const found = homeText;
  static const adoption = helpText;
  static const sage = home;
  static const sageDark = homeText;
  static const terracottaDark = accentText;
}

/// One status colour set. [solid] is a fill (badge, pin ring, icon tile) with
/// [onSolid] on top; [tint] is a soft background with [onTint] text.
@immutable
class StatusTone {
  const StatusTone({
    required this.solid,
    required this.onSolid,
    required this.tint,
    required this.onTint,
  });

  final Color solid;
  final Color onSolid;
  final Color tint;
  final Color onTint;

  static StatusTone lerp(StatusTone a, StatusTone b, double t) => StatusTone(
        solid: Color.lerp(a.solid, b.solid, t)!,
        onSolid: Color.lerp(a.onSolid, b.onSolid, t)!,
        tint: Color.lerp(a.tint, b.tint, t)!,
        onTint: Color.lerp(a.onTint, b.onTint, t)!,
      );
}

/// The three publication statuses that carry a colour.
enum AppStatus {
  /// Lost pet.
  lost,

  /// Needs help.
  help,

  /// Looking for a home, and found.
  home,
}

/// Theme-aware colours that Material's [ColorScheme] has no role for.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bodyText,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.lost,
    required this.help,
    required this.home,
    required this.placeDot,
    required this.photoScrim,
    required this.onPhotoScrim,
    required this.floatingShadow,
  });

  /// Long-form body text (Ink 2): a step softer than titles.
  final Color bodyText;

  /// The accent fill: liked heart, "new" dot, active Add button. Never text.
  final Color accent;
  final Color onAccent;

  /// The only accent tone allowed for text (pinned label, numbered points).
  final Color accentText;

  /// Lost pet.
  final StatusTone lost;

  /// Needs help.
  final StatusTone help;

  /// Looking for a home, and found.
  final StatusTone home;

  final Color placeDot;

  /// Dark chip over a photo (photo counter) and its text.
  final Color photoScrim;
  final Color onPhotoScrim;

  /// The one allowed shadow: floating elements over the map.
  final List<BoxShadow> floatingShadow;

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? light;

  StatusTone tone(AppStatus status) => switch (status) {
        AppStatus.lost => lost,
        AppStatus.help => help,
        AppStatus.home => home,
      };

  static const light = AppColors(
    bodyText: AppPalette.ink2,
    accent: AppPalette.accent,
    onAccent: AppPalette.ink,
    accentText: AppPalette.accentText,
    lost: StatusTone(
      solid: AppPalette.lost,
      onSolid: Colors.white,
      tint: AppPalette.lostTint,
      onTint: AppPalette.lostText,
    ),
    help: StatusTone(
      solid: AppPalette.help,
      onSolid: AppPalette.ink,
      tint: AppPalette.helpTint,
      onTint: AppPalette.helpText,
    ),
    home: StatusTone(
      solid: AppPalette.home,
      onSolid: Colors.white,
      tint: AppPalette.homeTint,
      onTint: AppPalette.homeText,
    ),
    placeDot: AppPalette.placeDot,
    photoScrim: Color(0xB80F0F10),
    onPhotoScrim: Colors.white,
    floatingShadow: [
      BoxShadow(
        color: Color(0x14000000),
        blurRadius: 12,
        offset: Offset(0, 2),
      ),
    ],
  );

  static const dark = AppColors(
    bodyText: Color(0xFFDCDCDF),
    accent: AppPalette.accent,
    onAccent: AppPalette.ink,
    accentText: AppPalette.accentTextDark,
    lost: StatusTone(
      solid: AppPalette.lost,
      onSolid: Colors.white,
      tint: Color(0xFF2A1614),
      onTint: Color(0xFFFF8A7A),
    ),
    help: StatusTone(
      solid: AppPalette.help,
      onSolid: AppPalette.ink,
      tint: Color(0xFF2A2110),
      onTint: Color(0xFFF7C464),
    ),
    home: StatusTone(
      solid: AppPalette.home,
      onSolid: Colors.white,
      tint: Color(0xFF10261D),
      onTint: Color(0xFF5FD3A6),
    ),
    placeDot: Color(0xFF7C7C84),
    photoScrim: Color(0xB80F0F10),
    onPhotoScrim: Colors.white,
    floatingShadow: [
      BoxShadow(
        color: Color(0x52000000),
        blurRadius: 12,
        offset: Offset(0, 2),
      ),
    ],
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      bodyText: Color.lerp(bodyText, other.bodyText, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      lost: StatusTone.lerp(lost, other.lost, t),
      help: StatusTone.lerp(help, other.help, t),
      home: StatusTone.lerp(home, other.home, t),
      placeDot: Color.lerp(placeDot, other.placeDot, t)!,
      photoScrim: Color.lerp(photoScrim, other.photoScrim, t)!,
      onPhotoScrim: Color.lerp(onPhotoScrim, other.onPhotoScrim, t)!,
      floatingShadow: t < 0.5 ? floatingShadow : other.floatingShadow,
    );
  }
}

/// Spacing scale: 4, 8, 12, 16, 24, 32. Screen side padding is [lg] (16).
class AppSpacing {
  const AppSpacing._();

  static const xxs = 2.0;
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const huge = 48.0;

  /// Side padding of every screen.
  static const screen = lg;
}

/// Radii: 6 badge, 12 thumbnail or photo inside a card, 16 card and alert row,
/// 20 to 24 sheet and preview card, pill for buttons, chips and search.
class AppRadii {
  const AppRadii._();

  static const badge = 6.0;
  static const photo = 12.0;
  static const card = 16.0;
  static const preview = 20.0;
  static const sheet = 24.0;
  static const dialog = 24.0;
  static const pill = 999.0;

  /// Text fields and other boxed controls.
  static const control = 16.0;

  // The previous small, medium and large steps, mapped onto the scale above.
  static const sm = photo;
  static const md = photo;
  static const lg = card;
}

/// Fixed component sizes from the design system.
class AppSizes {
  const AppSizes._();

  /// Primary, secondary and tonal buttons.
  static const button = 52.0;

  /// Small actions ("Смотреть", "Подробнее", profile buttons): 36 to 40.
  static const buttonSmall = 40.0;
  static const buttonCompact = 36.0;

  static const chip = 36.0;
  static const badge = 26.0;
  static const icon = 24.0;

  /// Minimum touch target.
  static const touch = 44.0;

  static const bottomBar = 72.0;
  static const searchField = 48.0;
}

class AppWidths {
  const AppWidths._();

  static const compact = 560.0;
  static const readable = 760.0;
  static const wide = 1080.0;
}

/// Responsive breakpoints shared by the shell and adaptive screens.
class AppBreakpoints {
  const AppBreakpoints._();

  static const medium = 720.0; // tablets: navigation rail
  static const expanded = 1100.0; // desktop: extended rail

  static bool isMedium(double width) => width >= medium;
  static bool isExpanded(double width) => width >= expanded;
}

/// Motion tokens. Durations collapse to zero when the platform requests
/// reduced motion.
class AppMotion {
  const AppMotion._();

  static const fast = Duration(milliseconds: 150);
  static const base = Duration(milliseconds: 240);
  static const curve = Curves.easeOutCubic;

  static Duration of(BuildContext context, [Duration d = base]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : d;
}
