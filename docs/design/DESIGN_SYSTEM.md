# Mushukistan design system: B · Чистый город with the warmth pass «Соседи»

Direction B was approved by the owner on 2026-12-13 (ADR-0030). On 2026-12-15 the owner found it clear but too
formal for an app about cats and picked the warmth direction «Соседи» (a friendly courtyard notice board), with
serious mode and the cat-head Add button taken from the direction «Кошачий квартал» (ADR-0031). B's layouts,
navigation and flows stay; «Соседи» is a visual layer on top of them.

This file lists the final tokens and component rules for the Flutter app (Android and web) and the public
homepage. The B mockups are in `docs/design/redesign-b/mockups/`; the warmth directions and their notes are on
the local design branch `design/warmth` (`docs/design/warmth/directions/`). Screen behaviour is specified in
`docs/UI_UX.md`; this file covers looks only.

Four principles:

1. **Photos lead.** Photos sit on white mats on an oat board, like notes pinned to a courtyard board. The
   interface stays quiet around them.
2. **One accent.** Orange marks only what is "alive": a like, something new, the cat-head Add button.
3. **Status in words.** A status colour always comes with a word or an icon, never colour alone.
4. **Serious when it matters.** Lost-pet and help-post pages drop every playful element (see "Serious mode").

## Where the tokens live

| What | File |
| --- | --- |
| Raw values, spacing, radii, sizes, `AppColors` | `frontend/lib/core/theme/app_design_tokens.dart` |
| Material theme (light and dark), type scale | `frontend/lib/core/theme/app_theme.dart` |
| Light/dark/system switch | `frontend/lib/core/theme/theme_controller.dart` |
| Shared components | `frontend/lib/core/widgets/app_components.dart`, `app_surface.dart`, `brand_header.dart` |
| Warmth primitives | `cat_head.dart`, `sticker.dart`, `app_mascot.dart`, `serious_mode.dart`, `app_empty_state.dart`, `ear_pin.dart` in `frontend/lib/core/widgets/` |
| Navigation bar and rail | `frontend/lib/core/widgets/app_shell_scaffold.dart` |
| Homepage styles | `website/src/site.css` |

Screens read colours from the theme (`Theme.of(context).colorScheme` and `AppColors.of(context)`), never from
hex values, so that the dark theme works.

## Fonts

Two families, both under the SIL Open Font License 1.1, bundled as variable font files with their licences and
never fetched at runtime:

| Family | Used for | Files |
| --- | --- | --- |
| Nunito | Titles, names, numbers, buttons, chips, badges, tab labels (`display*`, `headline*`, `title*`, `label*`) | `frontend/assets/fonts/Nunito.ttf`, `OFL-Nunito.txt`; the same pair in `website/src/` |
| Onest | Body text, captions, fields (`body*`) | `frontend/assets/fonts/Onest.ttf`, `OFL.txt`; the same pair in `website/src/` |

Both cover Russian Cyrillic and Uzbek Latin. Upstream Nunito sets the Uzbek apostrophes `ʻ` (U+02BB) and `ʼ`
(U+02BC) about twice as wide as Onest, which reads «qo ʻ shamiz» in large titles. The bundled Nunito has those two
glyphs narrowed to Onest's proportion by `frontend/tool/patch_nunito.py`; rerun it whenever the font is updated.

## Type scale

| Role | Family | Size / weight / spacing | Material role |
| --- | --- | --- | --- |
| Display | Nunito | 34 / 900 / −0.6, line height 1.1 | `displaySmall` |
| Large heading | Nunito | 28 / 900 / −0.4 | `headlineMedium` |
| Title | Nunito | 22 / 800 / −0.2 | `headlineSmall` |
| Post title, dialog title | Nunito | 20 / 800 / −0.2 | `titleLarge` |
| Headline | Nunito | 17 / 800 | `titleMedium` |
| Small heading | Nunito | 15 / 800 | `titleSmall` |
| Input text | Onest | 16 / 400, line height 1.5 | `bodyLarge` |
| Body | Onest | 15 / 400, line height 1.45 | `bodyMedium` |
| Caption | Onest | 13 / 400, muted | `bodySmall` |
| Label | Nunito | 14 / 700 | `labelLarge` |
| Badge text | Nunito | 12 / 700 (800 in badges, uppercase, +0.04em) | `labelMedium` |
| Micro, tab label | Nunito | 11 to 12 / 700 (800 on the active tab), muted | `labelSmall` |

Buttons 52 high use Nunito 16 / 800.

## Colours

### Light

| Role | Value | In code |
| --- | --- | --- |
| Ink: text, primary buttons | `#221A14` | `colorScheme.primary`, `onSurface` |
| Ink 2: long body text | `#3A2F27` | `AppColors.bodyText` |
| Muted | `#6E6157` (5.85:1 on paper, 5.24:1 on oat) | `colorScheme.onSurfaceVariant` |
| Line (hairlines) | `#EADFCF` | `colorScheme.outlineVariant` |
| Paper: screen background | `#FFFCF7` | `colorScheme.surface` |
| Oat: the feed board, chips, tonal fills | `#F6EFE4` | `AppColors.board`, `colorScheme.surfaceContainer` |
| Card mat: photo cards, tiles, menu groups | `#FFFFFF` | `AppColors.mat` |
| Apricot: active tab pill, selected chip | `#FFE8DC` (ink on it 14.5:1) | `AppColors.activePill` |
| Accent (fill only) | `#FF6A3D` | `AppColors.accent` |
| Liked heart | `#E04E1F` (3.9:1 on paper) | `AppColors.liked` |
| Accent as text | `#B8431A` (5.3:1 on paper) | `AppColors.accentText` |
| Error text and destructive actions | `#B42318` | `colorScheme.error` |

### Dark

| Role | Value |
| --- | --- |
| Background, feed board | `#17120F` |
| Surface (raised board, chips) | `#2C231D` |
| Card mat | `#231C17` |
| Apricot (active pill) | `#3D2518` |
| Line | `#3A2F27` |
| Text | `#F7EFE6` |
| Muted | `#B3A597` |
| Accent (fill only), liked heart | `#FF6A3D` |
| Accent as text | `#FF9A75` |
| Error text | `#FF8A7A` |

In the dark theme the primary button is near-white with ink text.

### Status

| Status | Solid | On solid | Tint (light) | Text on tint (light) | Tint (dark) | Text on tint (dark) |
| --- | --- | --- | --- | --- | --- | --- |
| Lost | `#D92D20` | White (4.83:1) | `#FFF1EF` | `#B42318` | `#2A1614` | `#FF8A7A` |
| Needs help | `#F5A524` | Ink (8.4:1) | `#FFF6E0` | `#8A5A00` | `#2A2110` | `#F7C464` |
| Looking for a home, found | `#087F58` | White (5.02:1) | `#E8F7F0` | `#067647` | `#10261D` | `#5FD3A6` |

### Places on the map

| Token | Light | Dark | Contrast |
| --- | --- | --- | --- |
| Place (`AppColors.place`, `AppPalette.place` / `.placeDark`) | `#2B59A6` | `#244C8F` | White icon 6.81:1 / 8.38:1 |
| On place (`AppColors.onPlace`) | White | White | |

One colour for every kind of place (vets, pharmacies, shops, shelters): a cool blue that no status, the accent or
the ink clusters use, so places read as their own layer while the warm photo pins stay first. The dark value is
darker because the dark theme dims the tiles to a mid grey. Against the tiles: light `#2B59A6` is 6.23:1 on land
`#F8F4F0`, 5.07:1 on buildings and 4.42:1 on parks; dark `#244C8F` is 3.66:1 on dimmed land, 3.03:1 on dimmed
buildings and 2.68:1 on dimmed parks, where the white ring (3.12:1) carries the edge. On dark chrome (the Places
pill, the layer sheet) the tile keeps its white ring or its white icon, because the fill alone is only about 2:1
there.

In code: `AppColors.of(context).lost`, `.help`, `.home`, each with `solid`, `onSolid`, `tint`, `onTint`. The home
green was `#0E9F6E` in B; white text on it reached only 3.39:1, so the warmth pass changed it in the app and on
the homepage.

Rules:

- The accent is a fill only: liked heart, "new" or unread dot, the Add button. It is never a text colour. The rare
  accent-coloured label uses "accent as text".
- The accent fill is 2.8:1 against paper. The Add button is identified by its ink plus (6:1 on the accent), its
  shape and its fixed central place, and it carries a screen-reader label, so it needs no ring.
- Amber is never text or a thin line on paper (2:1); it is a fill with ink on it, or a ring next to the word.
- Text contrast is at least 4.5:1, including 11 to 13 px labels (3:1 for large display text); non-text UI at least
  3:1.

## Shape, space, elevation

- Radii: 9 badge, 12 thumbnail, 16 card, control and text field, 18 photo inside a matted card, 22 matted card,
  tile and menu group, 24 preview card, sheet and dialog, pill (999) for buttons, chips and the search field.
  The mat around a photo is 4 px.
- Spacing: 2, 4, 8, 12, 16, 24, 32, 48. Screen side padding is 16; the feed board shows 12 px on each side of the
  cards on phones.
- Elevation: flat. Cards have a hairline and no shadow. Only elements that float over the map or a photo get the
  soft shadow `0 2px 12px rgba(0,0,0,.08)` (`AppColors.floatingShadow`); stickers have a 1 px offset shadow
  painted into the shape. No runtime blur anywhere.

## Motion

- Like: the heart pops (scale 1 → 1.25 → 1, 220 ms, `easeOutBack`) and three small paws rise 6 px and fade
  (400 ms).
- Tabs: an icon wiggles ±8° once (150 ms) when its tab becomes active.
- Under reduced motion (`MediaQuery.disableAnimations`) all of it is off: the like swaps icon and colour, the tab
  only changes its pill.

## Components

| Component | Spec | In code |
| --- | --- | --- |
| Primary button | Ink fill, white label (near-white with ink in dark), pill, 52 high | `FilledButton` |
| Secondary button | 1.5 px ink outline, pill, 52 high | `OutlinedButton` |
| Tonal button | Oat fill, pill | `FilledButton.tonal` |
| Small action | 36 to 40 high | `AppButtonStyles.compact` / `.small` |
| Chip | 40 high pill with a 52 dp target. Selected: apricot. Unselected: card mat with a hairline | `ChoiceChip`, `FilterChip`, `AppChipRow` |
| Status badge | Straight (never rotated), radius 9, solid status fill, icon and an uppercase Nunito 800 word | `StatusBadge`, `FeedStatusBadge` |
| Feed card | Card mat on the oat board, radius 22, 4 px mat, photo radius 18 in its current square frame; title (Nunito), text, then the author row under the photo | `feed_card_parts.dart` |
| Alert row | Status tint, radius 16, 48 px thumbnail, compact action | `AlertRow` |
| Search field | Pill, 48 high | `AppSearchField` |
| Photo pin | Round photo, 44 across, with two cat ears and a ring in the status colour (white for an ordinary cat); the selected pin grows to 64 on a stem. The tap target is 52 × 64 so the ears count. Each pin is drawn once per photo, status and size and cached (`EarPinCache`, at most 256 entries) | `PhotoPin`, `EarPinImage` |
| Cluster | Ink head with ears and a white outline, the count in Nunito | `ClusterPin` |
| Place | Rounded-square tile, 28 (radius 30 % of the side), in the place colour with a 2 px white ring, the category's filled white icon (vet: medical bag, pharmacy, shop: storefront, shelter: house) and a crisp 1.5 px drop. Selected: 40 with an ink outer ring, drawn above every other pin. A cluster of places is a tile-shaped badge (30 high) with the category's icon and the count in Nunito 900. The tap target stays 52 × 52 (64 × 64 for a cluster). The same tile, smaller, is the legend: the Places pill (12 px, ringed), the layer sheet chips (18 px) and the place sheet (40 px) | `PlaceTile`, `PlaceClusterTile` |
| Preview card | Radius 24, photo left, straight status badge, name, detail, compact action | `PreviewCard` |
| Round button over a photo or the map | Paper, 44 | `CircleIconButton` |
| Photo counter | Dark translucent chip, "1 / 3" | `PhotoCounter` |
| Detail list row | Hairline above, muted label, semibold value | `DetailRow` |
| Card | Card mat, hairline, radius 16 to 22, no shadow | `AppCard`, `Card` |
| Empty state | One widget for every empty list: an oat note (radius 22) with a short Nunito title («Пока пусто», «Всё спокойно»), a muted Onest message with the sentence and an optional action; the mascot peeks over its top edge with up to three stickers. Lost and help lists use the quiet version: an icon, no mascot, no stickers | `AppEmptyState` |
| Load error, loading | Stay serious: no mascot or stickers | `AppStatePanel`, progress indicator |
| Scrolling chip and tab rows | A 24 px fade only at an edge that has more to scroll (map chips, feed filters, profile tabs, forum categories, every `AppChipRow`) | `EdgeFade` |
| Basemap | The raster tiles as they are in the light theme; in the dark theme dimmed to 70 % brightness and 80 % saturation. Only the tiles are filtered, pins and overlays keep their colours. The tile set labels places in Russian in every language | `ThemedMapTiles` (main map and both location pickers) |
| Photo picker | 80 px thumbnails (radius 12) with a round remove button, then a dashed tonal add tile with "n/limit" | `AppPhotoPicker` |
| Text field | Oat fill; the label is always shown above the text (`labelText`), a placeholder goes to `hintText`; the counter shows from 80 % of the limit | `InputDecoration`, `appFieldCounter` |
| Back button of a pushed page | Pops when a page is underneath; otherwise opens the page's logical parent | `AppBackButton(fallbackLocation:)` |
| Icons | Material outline icons, 24 px. Filled only for the active state (active tab, liked heart, saved) | |
| Touch targets | At least 44 × 44 (48 for the Add button) | |

### Mascot

The app icon stays exactly as it is, in its own dark green and cream (owner decision, 2026-12-15): it is not
redrawn and not recoloured. The mascot is the icon's cat in those same colours: the cream cat with every line
and the pin's hole as in the icon, and a die-cut outline in the icon's dark green, cut out of
`frontend/assets/app_icon.png` by `frontend/tool/make_mascot.py` (`frontend/assets/mascot.png`). It is never
redrawn, posed or animated, and it is decorative (hidden from screen readers). It appears in empty states
(peeking over the note) and on the homepage. Where the brand sits next to the wordmark (the homepage header),
the mark is the icon itself, not the mascot.

### Stickers

Small die-cut vector shapes drawn in code: paw, heart, speech bubble, fish, house, pin, bowl. White outline,
1 px offset shadow, rotated −10 to +10°, 26 to 46 px. Colours: accent, sky `#7DB7DA`, pink `#F2A2B1`, peach
`#FFB38A`; never a status colour. Rules: chrome only (headers, empty states, the create screen, the profile
header), at most three per screen, never on or next to lost or help content. `Sticker` (`sticker.dart`).

### Serious mode

The lost-pet detail and the help-post detail are serious pages. `SeriousMode` wraps them, and inside it:

- a full-width status band runs under the photo in the status colour, with an icon, the word and the date (Lost:
  red with white text; Needs help: amber with ink text) (`PublicationStatusBand`);
- the main action is a full-width ink button, 56 high («Связаться с владельцем» where the post has a contact);
- there are no stickers, mascot, rotation, accent fields or jokes. `Sticker` and `AppMascot` refuse to render
  inside `SeriousMode` (they throw in debug builds), and `test/features/serious_mode_test.dart` guards it.

In lists (feed, map preview, profile) lost and help items keep the straight solid badge, and no playful element is
placed on or next to them.

### Navigation

- Phones: a paper bottom bar, 72 high, with a 1 px hairline on top and five items: Feed, Map, Add, Forum, Profile.
  Labels are Nunito 12 (800 on the active tab). The active item sits on an apricot pill with a filled ink icon;
  inactive items are muted with outline icons.
- From 720 px: a navigation rail. From 1100 px: the extended rail with labels. Same tokens and the same apricot
  pill.
- The wordmark is "Mushukistan" in Nunito with an accent-coloured dot (`BrandWordmark`).

### «+» button

The central Add button is a cat head (a rounded square with two ears, `CatHeadBorder`), filled with the accent
`#FF6A3D`, with an ink plus. One rule in both themes and in every state: 58 × 50 on the bottom bar, 52 × 44 on the
rail, at least a 48 dp target, no text label under it (its name stays as the tooltip and the screen-reader label,
which also says whether it is the open tab). No pill sits behind it. The cat-head geometry lives in one place,
`CatHeadGeometry` in `cat_head.dart`, which also draws the ears of the map pins and clusters. Avatars stay round.

## Homepage

The public homepage (`website/`) is the first surface built in the warmth pass, direction
«Соседи» (`docs/design/warmth/directions/neighbours/` on the design branch), with the closing call
to action of «Кошачий квартал». Its tokens are CSS variables at the top of `website/src/site.css`
for the light and the dark theme, with the same values as the app. `website/README.md` lists the sections.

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
| Forum card | On an oat band, one card (radius 28, 24 on phones; hairline; 40 px padding, 24/20 on phones): the heart sticker and the section heading, one sentence in Text 2, an ink primary action with the comment icon. Beside it (below on phones) an example topic on paper, radius 22: the forum's section chips (oat pills, Nunito 800 13; the topic's own section in ink, as the app selects it), the title in Nunito 900 20, a muted «Ответы» over a hairline, one reply bubble on card |
| Download card | The cat-head shape (`CAT_HEAD` in `build.py`) filled with the accent, ink text 6.02:1, a white QR plate, an ink button |
| Sticker | Die-cut: white 7 px outline under the colour, 1 px offset shadow, rotated −12 to +12 degrees, 30 to 44 px. Colours: accent, pink `#F2A2B1`, sky `#7DB7DA`, peach `#FFB38A`; never a status colour |

Rules:

- A status colour always comes with its word.
- Stickers are chrome: at most three per section, never on or within 24 px of a lost or help
  post. The lost post never tilts, moves or carries the mascot.
- Shadows only on what floats over the board: the phone and the pinned posts. Hairlines are borders.
- Motion: only the two drifting posts, CSS only, off under `prefers-reduced-motion`.
- The header mark is the app icon itself (`src/logo.png`). The mascot is the icon's cat in the icon's own colours
  with its dark-green die-cut outline, never redrawn or recoloured; it needs no extra outline in the dark theme.
- The captures show the app's warmth light theme in both page themes.
- The QR code is a real code for the Google Play page, shown on desktop only.
- The forum card uses the app's own forum words (section names, the suggested topic title,
  «Ответы»); it carries no capture, count or real post, and it is never placed on or next to a
  lost or help post.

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
- Warmth pass, app: the feed author row moved under the photo, as in the «Соседи» mockup; feed photos keep the
  current square frame instead of the mockup's ratio, so existing crops do not change; map pins have a 52 × 64
  tap target so the ears are part of it.
- Warmth pass, homepage: the map, community and mission sections of the B homepage were cut. The page is now the
  hero, «Кому нужна помощь прямо сейчас», «Как это работает» and the closing band; the map stays reachable from
  step 1, the lost post and the closing band.
