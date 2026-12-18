import 'package:flutter/material.dart';

/// Mushukistan design tokens: direction B "Чистый город" with the warmth pass
/// «Соседи» (a friendly courtyard notice board).
///
/// Identity: warm paper and warm ink, an oat board under white-matted photo
/// cards, an apricot pill for the active tab, one orange accent that is only
/// ever a fill (liked heart, "new" dot, the cat-head Add button), and three
/// status colours that always come with a word or an icon, never colour alone.
/// The full system is described in `docs/design/DESIGN_SYSTEM.md`.
///
/// These are the raw values. Widgets read colours from the theme
/// (`Theme.of(context).colorScheme` and [AppColors.of]) so that the dark theme
/// works; use [AppPalette] directly only where there is no context.
class AppPalette {
  const AppPalette._();

  // Light neutrals. Contrast on [paper]: ink 16.7, ink2 12.7, muted 5.9.
  static const ink = Color(0xFF221A14);
  static const ink2 = Color(0xFF3A2F27);
  static const muted = Color(0xFF6E6157);
  static const line = Color(0xFFEADFCF);

  /// Oat: the board under feed cards, tonal fills, chips (muted text 5.2).
  static const surface = Color(0xFFF6EFE4);
  static const paper = Color(0xFFFFFCF7);

  /// The white mat of a photo card, tiles and menu groups.
  static const card = Color(0xFFFFFFFF);

  /// The active tab pill and selected chip highlight (ink on it 14.5).
  static const apricot = Color(0xFFFFE8DC);

  // Dark neutrals. Contrast on [darkBackground]: text 16.3, muted 7.7.
  static const darkBackground = Color(0xFF17120F);
  static const darkSurface = Color(0xFF2C231D);
  static const darkCard = Color(0xFF231C17);
  static const darkApricot = Color(0xFF3D2518);
  static const darkLine = Color(0xFF3A2F27);
  static const darkText = Color(0xFFF7EFE6);
  static const darkMuted = Color(0xFFB3A597);

  // Accent: a fill only. [accentText] is the tone for the rare accent label.
  static const accent = Color(0xFFFF6A3D);
  static const accentText = Color(0xFFB8431A);
  static const accentTextDark = Color(0xFFFF9A75);

  /// The liked heart on light surfaces: the accent alone is 2.8:1 on paper.
  static const liked = Color(0xFFE04E1F);

  // Status: solid fill, tint background, text on the tint.
  static const lost = Color(0xFFD92D20);
  static const lostTint = Color(0xFFFFF1EF);
  static const lostText = Color(0xFFB42318);
  static const help = Color(0xFFF5A524);
  static const helpTint = Color(0xFFFFF6E0);
  static const helpText = Color(0xFF8A5A00);
  /// White text on it is 5.0:1 (the earlier #0E9F6E gave only 3.4:1).
  static const home = Color(0xFF087F58);
  static const homeTint = Color(0xFFE8F7F0);
  static const homeText = Color(0xFF067647);

  /// Places on the map (vets, pharmacies, shops, shelters): one blue for the
  /// whole layer, a hue no status, accent or cluster uses. White icon on it
  /// 6.8:1; on light tiles 6.2:1 (land) and 4.4:1 (parks).
  static const place = Color(0xFF2B59A6);

  /// [place] in the dark theme, where the tiles are dimmed to a mid grey:
  /// white icon 8.4:1, 3.7:1 on dimmed land (2.7:1 on dimmed parks, where the
  /// white ring carries the edge at 3.1:1).
  static const placeDark = Color(0xFF244C8F);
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
    required this.place,
    required this.onPlace,
    required this.photoScrim,
    required this.onPhotoScrim,
    required this.floatingShadow,
    required this.board,
    required this.mat,
    required this.activePill,
    required this.liked,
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

  /// Place markers on the map (vets, pharmacies, shops, shelters) and the
  /// legend that names them: a filled tile with a white ring.
  final Color place;

  /// The icon and count on [place].
  final Color onPlace;

  /// Dark chip over a photo (photo counter) and its text.
  final Color photoScrim;
  final Color onPhotoScrim;

  /// The one allowed shadow: floating elements over the map.
  final List<BoxShadow> floatingShadow;

  /// The oat board behind matted cards (feed, profile header, empty notes).
  final Color board;

  /// The white mat of a photo card, tiles and grouped menus.
  final Color mat;

  /// The apricot pill behind the active tab and selected chips.
  final Color activePill;

  /// The liked heart.
  final Color liked;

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
    place: AppPalette.place,
    onPlace: Colors.white,
    photoScrim: Color(0xB8221A14),
    onPhotoScrim: Colors.white,
    floatingShadow: [
      BoxShadow(
        color: Color(0x1F3C2814),
        blurRadius: 12,
        offset: Offset(0, 2),
      ),
    ],
    board: AppPalette.surface,
    mat: AppPalette.card,
    activePill: AppPalette.apricot,
    liked: AppPalette.liked,
  );

  static const dark = AppColors(
    bodyText: Color(0xFFE6DCD1),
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
    place: AppPalette.placeDark,
    onPlace: Colors.white,
    photoScrim: Color(0xB8221A14),
    onPhotoScrim: Colors.white,
    floatingShadow: [
      BoxShadow(
        color: Color(0x52000000),
        blurRadius: 12,
        offset: Offset(0, 2),
      ),
    ],
    board: AppPalette.darkBackground,
    mat: AppPalette.darkCard,
    activePill: AppPalette.darkApricot,
    liked: AppPalette.accent,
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
      place: Color.lerp(place, other.place, t)!,
      onPlace: Color.lerp(onPlace, other.onPlace, t)!,
      photoScrim: Color.lerp(photoScrim, other.photoScrim, t)!,
      onPhotoScrim: Color.lerp(onPhotoScrim, other.onPhotoScrim, t)!,
      floatingShadow: t < 0.5 ? floatingShadow : other.floatingShadow,
      board: Color.lerp(board, other.board, t)!,
      mat: Color.lerp(mat, other.mat, t)!,
      activePill: Color.lerp(activePill, other.activePill, t)!,
      liked: Color.lerp(liked, other.liked, t)!,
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

/// Radii: 9 badge, 12 thumbnail, 16 card and alert row, 18 photo inside a
/// matted card, 22 matted card and tile, 24 sheet and preview card, pill for
/// buttons, chips and search.
class AppRadii {
  const AppRadii._();

  static const badge = 9.0;
  static const photo = 12.0;
  static const card = 16.0;

  /// A matted photo card (feed, profile grid) and create/menu tiles.
  static const mattedCard = 22.0;

  /// The photo inside a matted card (the 4 px white mat around it).
  static const mattedPhoto = 18.0;

  /// The white mat around a photo.
  static const mat = 4.0;
  static const preview = 24.0;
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
