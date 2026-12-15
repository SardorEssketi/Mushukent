# Mushukistan design system: direction B · Чистый город

Approved by the owner on 2026-12-13. This file lists the final tokens and component rules for the Flutter
app (Android and web) and the public homepage. The mockups it was built from are in
`docs/design/redesign-b/mockups/`. Screen behaviour is specified in `docs/UI_UX.md`; this file covers looks only.

Three principles:

1. **Photos lead.** Photos run edge to edge and are cropped to fill. The interface stays quiet around them.
2. **One accent.** Orange marks only what is "alive": a like, something new, the open Add button.
3. **Status in words.** A status colour always comes with a word or an icon, never colour alone.

## Where the tokens live

| What | File |
| --- | --- |
| Raw values, spacing, radii, sizes, `AppColors` | `frontend/lib/core/theme/app_design_tokens.dart` |
| Material theme (light and dark), type scale | `frontend/lib/core/theme/app_theme.dart` |
| Light/dark/system switch | `frontend/lib/core/theme/theme_controller.dart` |
| Shared components | `frontend/lib/core/widgets/app_components.dart`, `app_surface.dart`, `brand_header.dart` |
| Navigation bar and rail | `frontend/lib/core/widgets/app_shell_scaffold.dart` |
| Homepage styles | `website/src/site.css` |

Screens read colours from the theme (`Theme.of(context).colorScheme` and `AppColors.of(context)`), never from
hex values, so that the dark theme works.

## Font

Onest (SIL Open Font License 1.1), bundled as one variable font file with its licence:
`frontend/assets/fonts/Onest.ttf` and `OFL.txt`, and the same pair in `website/src/`. It is never fetched at
runtime. The file is the official one from the google/fonts repository (`ofl/onest`), weights 100 to 900. It
covers Russian Cyrillic and Uzbek Latin, including `ʻ` (U+02BB) and `ʼ` (U+02BC).

## Type scale

| Token | Size / weight / spacing | Material role |
| --- | --- | --- |
| Display | 34 / 700 / −1.0 | `displaySmall` |
| (large heading) | 28 / 700 / −0.8 | `headlineMedium` |
| Title | 22 / 700 / −0.4 | `headlineSmall` |
| (post title, dialog title) | 20 / 700 / −0.4 | `titleLarge` |
| Headline | 17 / 700 / −0.2 | `titleMedium` |
| (small heading) | 15 / 700 | `titleSmall` |
| (input text) | 16 / 400, line height 1.5 | `bodyLarge` |
| Body | 15 / 400, line height 1.45 | `bodyMedium` |
| Caption | 13 / 400, muted | `bodySmall` |
| Label | 14 / 600 | `labelLarge` |
| (badge text) | 12 / 600 | `labelMedium` |
| Micro, tab label | 11 / 500 to 600, muted | `labelSmall` |

Buttons 52 high use 16 / 600.

## Colours

### Light

| Role | Value | In code |
| --- | --- | --- |
| Ink: text, primary buttons, selected chip | `#0F0F10` | `colorScheme.primary`, `onSurface` |
| Ink 2: long body text | `#2B2B2E` | `AppColors.bodyText` |
| Muted | `#6B6B70` | `colorScheme.onSurfaceVariant` |
| Line | `#ECECEE` | `colorScheme.outlineVariant` |
| Surface: chips, tonal buttons, fields | `#F3F3F4` | `colorScheme.surfaceContainer`, `secondaryContainer` |
| Paper | `#FFFFFF` | `colorScheme.surface` |
| Accent (fill only) | `#FF6A3D` | `AppColors.accent` |
| Accent as text | `#C2410C` | `AppColors.accentText` |
| Error text and destructive actions | `#B42318` | `colorScheme.error` |

### Dark

| Role | Value |
| --- | --- |
| Background | `#0F0F10` |
| Surface | `#1F1F22` |
| Line | `#2A2A2E` |
| Text | `#F5F5F6` |
| Long body text | `#DCDCDF` |
| Muted | `#A0A0A8` |
| Accent (fill only) | `#FF6A3D` |
| Accent as text | `#FF9A75` |
| Error text | `#FF8A7A` |

In the dark theme the primary button and the selected chip are near-white with ink text.

### Status

| Status | Solid | Tint (light) | Text on tint (light) | Tint (dark) | Text on tint (dark) |
| --- | --- | --- | --- | --- | --- |
| Lost | `#D92D20` | `#FFF1EF` | `#B42318` | `#2A1614` | `#FF8A7A` |
| Needs help | `#F5A524` | `#FFF6E0` | `#8A5A00` | `#2A2110` | `#F7C464` |
| Looking for a home, found | `#0E9F6E` | `#E8F7F0` | `#067647` | `#10261D` | `#5FD3A6` |

In code: `AppColors.of(context).lost`, `.help`, `.home`, each with `solid`, `onSolid`, `tint`, `onTint`.

Rules:

- The accent is a fill only: liked heart, "new" or unread dot, the open Add button. It is never a text colour.
  The rare accent-coloured label (a pinned topic, the numbered points on the homepage) uses "accent as text".
- White text on the green or amber solid does not reach 4.5:1. Text goes on the tint; only "lost" uses a solid
  badge with white text. On the amber solid, icons are ink.
- Exception, on a photo: the Feed status badge sits on the photo, where a tint would not hold its contrast. There
  all three statuses use the solid fill: white text on red, ink text on amber and green (at least 4.5:1).
- Text contrast is at least 4.5:1, including 11 to 13 px labels (3:1 for large display text).

## Shape, space, elevation

- Radii: 6 badge, 12 thumbnail and photo inside a card, 16 card, alert row and text field, 20 preview card,
  24 sheet and dialog, pill (999) for buttons, chips and the search field.
- Spacing: 4, 8, 12, 16, 24, 32. Screen side padding is 16.
- Elevation: flat. Cards have a hairline and no shadow. Only elements that float over the map get the soft
  shadow `0 2px 12px rgba(0,0,0,.08)` (`AppColors.floatingShadow`).

## Components

| Component | Spec | In code |
| --- | --- | --- |
| Primary button | Ink fill, white label, pill, 52 high | `FilledButton` |
| Secondary button | 1.5 px ink outline, pill, 52 high | `OutlinedButton` |
| Tonal button | Surface fill, pill | `FilledButton.tonal` |
| Small action | 36 to 40 high | `AppButtonStyles.compact` / `.small` |
| Chip | 34 to 36 high, pill. Selected: ink fill, white text. Unselected: Surface fill | `ChoiceChip`, `FilterChip`, `AppChipRow` |
| Status badge | 26 high, radius 6, 12 px bold uppercase | `StatusBadge` |
| Alert row | Status tint, radius 16, 48 px thumbnail, compact action | `AlertRow` |
| Search field | Pill, 48 high | `AppSearchField` |
| Photo pin | 44 round, white ring; status ring; selected 64 with a stem | `PhotoPin` |
| Cluster | Black circle, white count | `ClusterPin` |
| Place | Small grey dot | `PlaceDot` |
| Preview card | Radius 20, photo left, status line, name, detail, compact action | `PreviewCard` |
| Round button over a photo or the map | Paper white, 44 | `CircleIconButton` |
| Photo counter | Dark translucent chip, "1 / 3" | `PhotoCounter` |
| Detail list row | Hairline above, muted label, semibold value | `DetailRow` |
| Card | Paper, hairline, radius 16, no shadow | `AppCard`, `Card` |
| Photo picker | 80 px thumbnails (radius 12) with a round remove button, then a dashed tonal add tile with "n/limit". With a camera the tile opens a sheet: gallery or camera | `AppPhotoPicker` |
| Text field | Surface fill; the label is always shown above the text (`labelText`), a placeholder goes to `hintText`; the counter shows from 80% of the limit | `InputDecoration`, `appFieldCounter` |
| Back button of a pushed page | Pops when a page is underneath; otherwise opens the page's logical parent | `AppBackButton(fallbackLocation:)` |
| Feed status badge | On the photo, top left, 12 px in; 26 high, radius 6, solid status fill, short uppercase label with an icon | `FeedStatusBadge` |
| Icons | Material outline icons, 24 px. Filled only for the active state (active tab, liked heart, saved) | |
| Touch targets | At least 44 × 44 | |

### Navigation

- Phones: a paper-white bottom bar, 72 high, with a 1 px hairline on top and five items: Feed, Map, Add, Forum,
  Profile. Labels are 11 px. The active item is ink with a filled icon; inactive items are muted with outline
  icons. Add is a rounded square (52 × 40, radius 14) without a text label; see "«+» button" below. Its name
  stays as the tooltip and the screen-reader label.
- From 720 px: a navigation rail. From 1100 px: the extended rail with labels. Same tokens; the active item has
  a Surface-grey pill behind it.
- The wordmark is "Mushukistan" with an accent-coloured dot (`BrandWordmark`).

### «+» button

One rule in both themes, on the bottom bar and on the rail (44 × 34, radius 12, there):

| State | Fill | Glyph | In code |
| --- | --- | --- | --- |
| Another tab is open | Primary: ink `#0F0F10` (light), near-white `#F5F5F6` (dark) | White (light), ink (dark) | `colorScheme.primary` / `onPrimary` |
| Add is open | Accent `#FF6A3D` | Ink | `AppColors.accent` / `onAccent` |

The accent is a fill for the active state only, so the button is never orange while another tab is open.

## Homepage

The public homepage (`website/`) is the first surface built in the warmth pass, direction
«Соседи» (`docs/design/warmth/directions/neighbours/` on the design branch), with the closing call
to action of «Кошачий квартал». Its tokens are CSS variables at the top of `website/src/site.css`
for the light and the dark theme; until the app's own warmth tokens land, the homepage and the app
differ in paper, ink and type. `website/README.md` lists the sections.

| Token | Light | Dark |
| --- | --- | --- |
| Paper (page) | `#FFFCF7` | `#17120F` |
| Oat (band, board, steps) | `#F6EFE4` | `#2C231D` |
| Card (tiles, pinned posts) | `#FFFFFF` | `#231C17` |
| Apricot (active language, highlighter, my bubble) | `#FFE8DC` | `#3D2518` |
| Ink | `#221A14` | `#F7EFE6` |
| Text 2 (body on cards) | `#4F443B` | `#D9CBBB` |
| Muted | `#6E6157` | `#B3A597` |
| Line (hairlines) | `#EADFCF` | `#3A2F27` |
| Accent (fill only: wordmark dot, unread dot, download card) | `#FF6A3D` | `#FF6A3D` |
| Closing band | Ink `#221A14`, paper text | `#3D2518`, `#F7EFE6` text |
| Status badges (both themes) | Lost `#D92D20` + white, Needs help `#F5A524` + ink, Looking for a home `#087F58` + white | same |

| Element | Spec |
| --- | --- |
| Type | Nunito 900 for `h1`/`h2`/`h3` and names, 800 for buttons, badges, languages; Onest for body |
| Display heading | 42 to 60 px / 900 / −0.02em, two lines at 1440 in Russian; the key word on an apricot highlighter |
| Section heading | 31 to 44 px / 900, with a sticker before it |
| Primary action | Ink pill, 52 high, Nunito 800 16, optional 20 px icon. Near-white with ink text in the dark theme |
| Secondary action | 1.5 px ink outline pill, 52 high |
| Pill link | Oat fill, 44 high, Nunito 800 15 |
| Status badge | Radius 9, 26 high, icon 13 px and the word, uppercase Nunito 800 12, +0.04em |
| Notice board | Oat, radius 40 (28 on phones); the feed capture in an ink phone frame (radius 40, 9 px bezel; line-coloured bezel in the dark theme); the mascot peeks over the phone |
| Pinned post | Card, radius 22, 6 px mat, photo radius 17, the float shadow. Lost: straight, on a plain tack. Help and home: tilted 3 and −2.5 degrees, drifting 6 px |
| Status tile | Card, radius 28, hairline; inside, a post on paper, radius 22. Lost tile is the wide one, with "last seen" and a full-width ink button |
| Step | Oat, radius 28; a 220 px vignette on card (map fragment, comment bubbles, notifications); a 30 px ink number |
| Download card | The cat-head shape (`CAT_HEAD` in `build.py`) filled with the accent, ink text 6.02:1, a white QR plate, an ink button |
| Sticker | Die-cut: white 7 px outline under the colour, 1 px offset shadow, rotated −12 to +12 degrees, 30 to 44 px. Colours: accent, pink `#F2A2B1`, sky `#7DB7DA`, peach `#FFB38A`; never a status colour |

Rules:

- A status colour always comes with its word.
- Stickers are chrome: at most three per section, never on or within 24 px of a lost or help
  post. The lost post never tilts, moves or carries the mascot.
- Shadows only on what floats over the board: the phone and the pinned posts. Hairlines are borders.
- Motion: only the two drifting posts, CSS only, off under `prefers-reduced-motion`.
- The mascot is the app icon's cat, never redrawn; in the dark theme it gets a 1.5 px light outline.
- The captures show the app's design B light theme in both page themes.
- The QR code is a real code for the Google Play page, shown on desktop only.

## Decisions and known differences from the mockups

- Icons are the Material outline set (about 2 px stroke), not a custom 1.8 px set: no icon package was added.
- `colorScheme.error` is `#B42318` (the "text on lost tint" red) rather than the solid `#D92D20`, so that error
  text keeps 4.5:1 on both paper and the grey field fill. The solid red is used for the lost badge and pin ring.
- The second hero line on the homepage is darker than the mockup's `#A3A3A8`, which does not reach 3:1 on white.
- Homepage, warmth pass: the help card has no sticker (the «Соседи» mockup put a bowl on it, which breaks
  the "never on lost or help content" rule) and the heart sticker under the lost card is dropped; the hero
  phone shows the real design B feed capture in the page's language instead of the direction's RU mockup
  `feed.png`; step 1 shows a fragment of the real map capture instead of drawn ear pins; the lost post's
  button opens the map («Смотреть на карте») instead of a «Связаться с владельцем» button that would go
  nowhere; the closing band has one «Открыть карту» button instead of district chips (no district route).
- The mockups' "#7 в районе" rank and "Подписаться" button are illustrations of features that do not exist
  and are not implemented.
- Map tiles are not restyled.
