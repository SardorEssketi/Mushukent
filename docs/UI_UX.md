UI_UX.md

Mushukistan MVP UI/UX Specification

Version: 1.0 (MVP)
Primary platform: Android (Flutter)

1. Purpose
----------
This document describes every MVP screen in detail, including navigation flows, layout structure, interactions, and edge cases. It is the canonical UI/UX reference before implementation.

2. Design Principles
--------------------
- Feed-first navigation and discovery, with map as a location view.
- Minimal interactions to complete key tasks.
- Four contribution types: Cat post, Cat needs help, Lost Pet, and Find a new home. Cat records remain internal entities.
- Fast perceived performance on mid-range Android devices.
- Accessibility and readability over visual complexity.
- Visual language: design direction B «Чистый город» (owner decision, 2026-12-13). Photos lead and are cropped to fill; one orange accent used only as a fill; a status colour always comes with a word or an icon. Tokens, type scale, colours and component rules are in `docs/design/DESIGN_SYSTEM.md`; the mockups are in `docs/design/redesign-b/mockups/`. Where a mockup and this document disagree on behaviour, this document wins.
- Warmth pass «Соседи» (owner decision, 2026-12-15, ADR-0031): B stays, with a warmer layer on top: warm paper and ink, an oat board under white-matted photo cards, Nunito for titles, numbers, buttons and labels (Onest for body text), an apricot pill for the active tab, a cat-head Add button, cat ears on map pins, the app icon's cat as a mascot in empty states, and small die-cut stickers in the chrome only. Lost-pet and help-post pages are serious: none of the playful layer appears there. Screens, flows and navigation do not change.

3. Global App Structure
-----------------------
3.1 Primary Navigation
Bottom navigation with 5 tabs on main tab roots:
1. Feed
2. Map
3. Add
4. Forum (since 2026-12-02, ADR-0026; this position was the Leaderboard tab)
5. Profile

The Leaderboard is no longer a tab: a trophy button left of the bell in the Feed header opens it
as a pushed page with a back button (accessible name «Лидеры» / "Leaderboard" / "Yetakchilar").
The `/leaderboards` link still works.

3.2 Shared UI Elements
- App bar on screens that need title/actions.
- Bottom navigation is visible on main tab roots and hidden after entering a creation workflow. `/add` remains a normal tab with navigation visible.
- Design B (2026-12-13): the bottom bar is paper white, 72 high, with a hairline on top. The active tab is ink with a filled icon; the others are muted with outline icons. Add is a rounded square without a text label (the theme's primary fill: ink in the light theme, near-white in the dark theme; the accent fill only while Add is open, in both themes); its name remains as the tooltip and the screen-reader label. The navigation rail (from 720 px, extended from 1100 px) uses the same tokens.
- Warmth pass «Соседи» (2026-12-15): the active tab's icon sits on an apricot pill, tab labels are Nunito (extra-bold on the active tab), and the active icon wiggles once (±8°, 150 ms; off under reduced motion). Add is a cat head (two ears on a rounded square) in the accent fill with an ink plus, no ring and no text label, in both themes and whether or not Add is open, on the bottom bar and the rail; its name and hit area are unchanged.
- Polish pass (2026-12-14): a page opened by its address (a link, a refresh) always shows a back arrow. With no page underneath it leads to the logical parent: the Forum, the publication, Login, the Profile, Settings or the Feed. On the map, a selected marker is moved into the free band between the layer pills and its preview, and the row of pills fades at its end. Notification titles put the name first in the nominative («Сабина: ответ на ваш комментарий»).
- Selecting a different tab opens that tab's root route. Returning to a tab does not restore a nested edit or settings screen.
- Re-tapping the active Feed root scrolls its existing feed to the top; returning to Feed from another tab preserves its scroll position.
- Consistent cards for cat/post summary.

3.3 Global States
- Loading (skeletons/spinners)
- Empty
- Error with retry
- Offline/no network notification: a request that never reached the server reads the same on
  every screen that uses the shared helper (Feed and its pages, Forum list and topic): «Нет связи.
  Проверьте интернет и попробуйте ещё раз.» / "No connection. Check your internet and try again." /
  «Aloqa yoʻq. Internetni tekshirib, qayta urinib koʻring.» (QA P13). Other failures keep the
  screen's own message.

4. Navigation Flows
-------------------
4.1 First Launch Flow
- App opens -> Feed tab while session restoration runs independently.
- If no valid token/session -> remain in the public product as a guest.
- If valid token -> restore authenticated account state without an auth/feed redirect chain.
- Guests are asked to sign in only when they choose an identity-dependent action.

4.2 Authenticated Main Flow
- Default landing tab: Feed
- User can switch between main tabs anytime; creation workflows hide bottom navigation until the user finishes or backs out.
- Deep links to posts open details screens and preserve back stack.
- Pages outside the tabs (topic, post, lost pet, rehoming post, public profile and its lists,
  inbox, Leaders, moderation queue) opened by their address (a shared link, a bookmark, a refresh)
  have nothing underneath: their back arrow and Android Back open the tab they belong to (Forum
  for topics, Profile for moderation, Feed otherwise) instead of leaving the app. Opened from
  inside the app they pop as usual.
- Web: a page opened over a tab shows its own address in the address bar, so refresh, a copied
  link and browser Back work on it.
- An unknown address shows a localized "page not found" page with a button and a back arrow to
  the Feed. Under a signed-in area (`/profile/...`) opened while the stored session is still
  being checked, the waiting page shows only "Restoring session..." (no "Account required"),
  then the same not-found page (E2E-13).
- A failed request is explained in the app's language, chosen by the server's error code
  (`AppStrings.apiError`): the server's own message is English and is never shown. Unknown codes
  get a general "something went wrong"; no connection gets "Нет связи…" (QA P2, APP-02).

4.3 Create Flow
- User taps Add.
- Cat post opens one casual form for general cat content, including the user's own cat, a street cat, a photo, a moment, or an update. The form accepts 1–5 photos, an optional cat name, optional location, and optional note. Gallery and camera use the existing image preparation pipeline. A chosen location may show the post on Map under existing visibility rules.
- Cat needs help opens the same form with a stronger help context. It requires 1–5 photos, a location, and a description of the help needed; cat name remains optional. Location can come from the current location service or a bounded map picker. Published help posts appear in Feed and Map under existing visibility rules.
- Both ordinary post types publish through `/posts` with their existing internal `observation` or `needs_help` kind. After a successful publication (E2E-07, UX-03) the app opens the new publication's page over the Feed, with a concise localized snackbar; Back returns to the Feed, scrolled to the top. Lost Pet and rehoming pages show the author, on that first visit only, a banner «Поделитесь ссылкой: так объявление увидит больше людей.» with a Share button (closable). Every kind refreshes the "My posts" lists. The ordinary-post draft retains photos, kind, name, location, and text while using the map picker.
- Lost Pet and Find a new home retain their existing creation and lifecycle flows.

4.4 Moderation Flow (for moderators)
- Profile -> Moderator tools -> Reports list -> report detail -> action (resolve/dismiss/remove content)

5. Screen Specifications
------------------------
5.1 Startup and Authentication Requirement Screens
- Purpose: keep public browsing available while session restoration runs and explain authentication only when an action requires identity.
- Layout:
  - the web shell shows a minimal loading surface until Flutter renders its first frame;
  - an action-level authentication screen offers Sign in, Create account, and Continue browsing.
  - its text names the action that needs an account (PLAN_BATCH3B 0.4): «Войдите, чтобы поставить
    лайк», «…чтобы ответить» (forum replies and replies to a comment), «…чтобы написать
    комментарий», «…чтобы создать тему», «…чтобы увидеть контакт», «…чтобы заблокировать
    пользователя»; the general text when the action is unknown. The gate URL carries
    `reason=like|reply|comment|newTopic|contact|block`.
- Interaction:
  - public routes remain usable without waiting for session restoration;
  - after successful authentication, return to the intended protected route when safe.
  - finishing the action after sign-in (PLAN_BATCH3B 0.4, §8): the gate opens Login or Create
    account over the page the guest was on, so the tab underneath stays as it was. After
    signing in the app goes back to that page: the Feed keeps its scroll position and loaded
    posts (only the viewer's liked and saved marks are refreshed). A like the guest tapped is
    then applied, with «Лайк поставлен» (an "already liked" answer counts as done). A comment or
    reply the guest started reopens the field, focused, with the same reply target; nothing is
    sent. Contacts are not revealed by themselves: the Contact button is there to tap. These
    intents live in memory for 10 minutes and are dropped when an account signs out or another
    signs in. A sign-up that needs email verification continues in a new tab and does not
    replay them.
- Edge cases:
  - expired access token with refresh/session token -> silently refresh before routing.
  - invalid refresh/session token -> clear auth state and continue as guest. At start-up a
    snackbar says why («Сессия истекла. Войдите снова.», or the suspension text) with a
    «Войти» action (APP-09).
  - the server ends the session while the app is in use (expired, revoked elsewhere, account
    suspended; E2E-03): Login opens over the page the user was on, with the reason and the
    account's email filled in. Signing in returns to that page as it was, so a reply being
    typed is still there. On a page a guest cannot open (Profile, Add, Settings) Login
    replaces the pages instead and signing in opens that page again. Signing out in the app
    still opens the Feed with no message.
  - transient refresh failure -> public screens remain available.
  - corrupted or unavailable browser storage -> recover as guest; do not leave a blank page.

5.2 Login Screen
- Purpose: authenticate existing users.
- Layout:
  - title: "Sign in" («Вход», «Kirish»); QA P16: "Welcome back" greeted people with no account yet
  - linked "By continuing with Google, you agree to the Terms of Service and Privacy Policy" notice
  - "Continue with Google" button
  - simple "or continue with email" divider
  - email and password inputs
  - "Forgot password?" link under the password (opens Reset Password with the typed email,
    passed in memory, never in the URL)
  - login button
  - link to Register screen; over a page (the sign-in gate, the Feed's Login button) Login and
    Register replace each other, so the page stays underneath and sign-in still returns to it
  - a back arrow (UX-19): to the page underneath, or to the Feed when Login was opened by its
    address or a redirect; Register and Verify Email have the same arrow
  - Login, Register and Verify Email open without a transition (APP-03), like the other
    sign-in and session pages
  - after a password reset: the email is filled in and an info line says the password changed
    and every device was signed out (in an Android browser: "sign in to the app")
- Interactions:
  - submit via button or keyboard action.
  - disable button while request pending.
  - every failure ends the pending state (APP-08): an unexpected error that is not a server
    answer shows the generic "Something went wrong. Try again." line and enables the form
    again; the same holds for Register and "Continue with Google".
- Validation:
  - email format check,
  - password required.
- Error states:
  - invalid credentials,
  - email not verified,
  - network timeout,
  - server unavailable.
- Edge cases:
  - repeated failed attempts -> show cooldown messaging from rate-limit response.
  - unverified password account -> route to Verify Email screen with resend action.

5.3 Register Screen
- Purpose: create account.
- Layout:
  - linked "By continuing with Google, you agree to the Terms of Service and Privacy Policy" notice
  - "Continue with Google" button
  - simple "or continue with email" divider (Russian «или зарегистрируйтесь по почте»; the Login
    screen's «или войдите по почте» is for signing in)
  - name
  - email
  - password
  - one checkbox accepting both linked Terms of Service and Privacy Policy
  - in Russian the link titles take the case the sentence needs: «вы соглашаетесь с Условиями
    использования и Политикой конфиденциальности», «Я принимаю Условия использования и Политику
    конфиденциальности» (QA P16)
  - register button
  - link to Login
- Interactions:
  - tapping Register after valid fields submits registration using the current app language.
  - clicking Google is a deliberate acceptance action for the linked legal notice; acceptance remains versioned and recorded by the backend.
- Validation:
  - email valid,
  - password min 8,
  - name required, max 100.
- Success:
  - show Verify Email screen; password users cannot log in until confirmation is complete.
    This holds for every entry point (Login, the sign-in gate, the Feed welcome card), also when
    Register or Login was opened over a tab; the same applies to a sign-in with an unverified
    address.
- Edge cases:
  - duplicate normalized email gets a generic next-steps message and creates no second user; do not reveal whether an address already has an account.
  - weak password,
  - network failure.

5.4 Verify Email Screen
- Purpose: complete email confirmation before allowing password login.
- Layout (after sign-up, no link):
  - confirmation title
  - explanatory copy using the pending email address
  - resend verification action
  - in development only, "Verify now" when a development token is available; it opens the
    same page an email link opens
  - link back to Login and "Forgot password?"; Back to login fills in the address that waits for
    verification, so after opening the link elsewhere only the password is left (RET-08)
- Layout (opened from the email link):
  - the address from the link, a password field, "Verify and sign in" and "Forgot password?"
  - the page first tries the link alone; only an account with a password is asked for it
    (`PASSWORD_REQUIRED`). The right password verifies and signs in; a wrong one shows the
    error and leaves the account unverified. After signing in the app lands as after a login
    and says «Почта подтверждена. Вы вошли в аккаунт.» (UX-23).
  - an account created with Google is verified by the link alone: "Email verified. Sign in
    with Google." and a Continue to login button.
- Interactions:
  - resend verification email
  - resend action starts a 60-second cooldown before it can be pressed again.
  - Android Back opens the Feed (the page is the only one, so Back used to close the app).
- Edge cases:
  - expired token -> show failure with Retry and Back to login
  - already verified account with the link -> the password signs in

5.4a Forgot Password Screen (`/forgot-password`)
- Purpose: request a reset link (RET-03).
- Layout: title "Reset password", email field, "Send link", Back to login.
- After sending, always the same line ("If an account uses this address, we sent an email
  with a link...") whether or not the address has an account; the button shows "Send again in
  N s" for 60 seconds. A 429 shows the wait time from `Retry-After` and disables the button
  for that long.
- A signed-in user is sent to the Feed.

5.4b Reset Password Screen (`/reset-password?token=...`)
- Purpose: set a new password from the emailed link.
- On open the token moves into memory and the address bar shows `/reset-password` without
  the token (no extra history entry).
- Layout: title "New password", new password and confirmation (8-128 characters, must
  match), "Save password".
- Success: Login with the email filled in and the "password changed, signed out everywhere"
  line; a tab that was signed in is signed out.
- A used, expired or missing token: "This link is invalid or has expired. Request a new
  one." and "Request a new link" (opens Forgot Password).

5.5 Account Security Screen
- Purpose: let a signed-in user review their email state and manage a Mushukistan password.
- Layout:
  - email address and Verified / Needs verification status
  - Change password only for accounts with a password
  - Log out
  - no Google connection state or manual Connect Google action
- Interactions:
  - changing a password requires the current password.
  - Google-only accounts have no Password section.
  - Google sign-in may ask once for the existing Mushukistan password directly
    inside the sign-in flow. Never direct users to provider management.

5.4.1 Authenticated Welcome Onboarding
- Purpose: greet newly authenticated users after email verification and sign-in.
- Trigger:
  - first authenticated app session for a user after they enter the main platform.
- Layout:
  - language selection dialog listing «Русский», «Oʻzbekcha» and «English», each language by its own
    name in every interface language
- Interactions:
  - selecting a language updates the app locale and persists the preferred language to the authenticated user profile.
  - the dialog is shown once per account on the device, also when a reload closes it without an
    answer; the language stays changeable in Settings.
  - there is no separate welcome or "support the developer" dialog: the support option lives in
    Profile, where the user looks for it (decision 2026-12-11, QA P20).
- Dialogs the app opens on its own (this language choice, the push permission prompt, the
  nearby-alert consent, the lost-pet and rehoming follow-ups) open one at a time; a second one
  waits until the first is closed (QA W3).
- Guests choose the language with the language button in the Feed header and on Login and
  Register; the choice is saved on the device and a new account starts in it.

5.5 Map Screen (Primary MVP Screen)
- Purpose: discover recently observed cats geographically.
- Layout:
  - full-screen map canvas, with a translucent surface band behind the status bar so its icons stay
    readable over the tiles (QA P18),
  - map labels come from the self-hosted `bright-ru` tile set and are Russian in every app language
    (tile data, not app text; `docs/maps/TILES_RUNBOOK.md`),
  - compact floating layer control with a count when filters differ from the default; manual refresh sits in the layer sheet,
  - Design B (2026-12-13): a row of floating layer pills sits at the top beside the round layer button: Cats, Needs help, Lost pets and Places (one pill for all place layers). Each pill switches its layer at once; the layer sheet stays for the full list. There is no search field on the map.
  - Design B (2026-12-13): cats, needs-help posts and lost pets are round photo pins (44 px, white ring; amber ring for needs help, red for lost; the selected pin grows to 64 px with a stem). Cat pins show the cover photo the map data already carries; lost-pet pins show an icon because the map data has no photo. Publication clusters are black circles with a white count; places are small grey dots that enlarge and show their category icon when selected (replaced on 2026-12-17, see below). Tap targets, marker names and clustering are unchanged.
  - legible crosshair recenter control that requests location only after a tap,
  - compact icon markers with round animal and rounded-square place shapes; alert markers use stronger fills,
  - zoom-aware category clusters with counts inside their marker body,
  - compact marker previews with clear actions and a bounded width on wide screens; a cat or Lost Pet preview shows the post's photo, name, date, author, text and counts, and opens the post when tapped.
  - Design B (2026-12-13): the cat or Lost Pet preview is a floating card over the map (photo on the left, uppercase status line, title, date and author, text, counts, one compact action) without a dimmed backdrop; a tap outside closes it. The place preview stays a bottom sheet.
  - Warmth pass «Соседи» (2026-12-15): photo pins and publication clusters wear the brand's cat ears (`CatHeadGeometry.ears`, the same shape as the + button). The ears take the ring colour: red for lost, amber with a thin `#8A5A00` outline (3:1 on light tiles) for needs help, home green `#087F58`, white for ordinary cats (which also get a soft inner ear; lost and help pins stay plain). Clusters are an ink head with ears, a white outline and the count in Nunito. The marker box of a pin or cluster is 64 px high so the ears are tappable while the circle stays centred on the point; a selected pin still stands on its stem. Each pin is rendered once into a cached image (see `docs/MAP_PERFORMANCE.md`). Layer pills are 40 px Nunito pills, apricot when on (the Cats pill has a paw icon). The preview card is rounded 24 with the photo inset (radius 18), a straight solid status badge with its icon for lost and help, the title in Nunito and a full-width ink button; nothing playful on lost or help cards. Places stay grey dots with a white ring.
  - Place markers (owner decision, 2026-12-17): the quiet grey dots were too easy to miss, so places are a layer of their own while the cats stay first. Every place is a 28 px rounded-square tile in one place colour (`AppColors.place`: `#2B59A6`, dark theme `#244C8F`) with a white 2 px ring and its category's filled white icon (vet, pharmacy, shop, shelter). The square sets places apart from the round cat pins, and the size stays below the 44 px photo pins. A selected place grows to 40 px with an ink outer ring and is drawn above every other pin, so it is never hidden under a neighbour. A cluster of places is a tile-shaped badge with the category's icon and the count. The place layer stays above the cats. Tap targets (52 × 52, 64 × 64 for clusters) and marker names are unchanged. The same tile is the legend: the Places pill shows a small ringed tile instead of a dot, the layer sheet's place chips show the tile with the category's icon, and the place sheet opens with the 40 px tile. Places at the same spot still overlap at street zoom (from 16 nothing is clustered). Contrast: white icon on the tile 6.8:1 (dark 8.4:1); the tile on light land 6.2:1, on dimmed land in the dark theme 3.7:1 (`docs/design/DESIGN_SYSTEM.md`).
- Visibility:
  - cats appear on the map only when their latest public observation is within the last 10 days.
- older cats remain available through Feed posts.
- Filters:
  - Animals: Cats, Cat needs help, Lost Pets.
  - Places: Veterinary Clinics, Veterinary Pharmacies, Pet Shops, Shelters.
  - Multiple layers may be visible together; layer changes apply immediately.
  - The layer sheet can show or hide all layers.
- Interactions:
  - pan/zoom map,
  - tap a cat or Lost Pet marker -> select it and open a short preview with a post action,
  - recenter on the user's location with a smooth transition and north-up map orientation,
  - tap vet/shop/shelter marker -> place preview with actions, address and hours first, then optional contact and description details,
  - tap the layer control -> choose visible marker types without a confirmation step,
  - filter selection updates marker set.
- Edge cases:
  - location permission denied -> show explanatory prompt and fallback to city-level default view.
  - no cats in visible area -> empty map helper message.
  - viewport data request failure -> keep existing markers and show a compact retry banner.

5.6 Cat Profiles
- Cat profile pages are not part of the MVP.
- Cat records are still used internally to group observations, display cat names in posts, and support map markers.

5.7 Create Entry Screen
- Purpose: choose what kind of cat update or help to share.
- Layout:
- A short introduction sits above four compact, fully tappable action cards: Cat post, Cat needs help, Lost Pet, and Find a new home.
- Design B (2026-12-13): the screen has no app bar. A large heading («Что добавим?» / "What shall we add?" / «Nima qoʻshamiz?») and one muted line sit above four large rows, each with an icon tile, the title, a one-line hint and a chevron: the Cat post row is grey, Cat needs help amber-tinted, Lost Pet red-tinted, Find a new home green-tinted. Draft entries are hairline rows under their heading.
- Warmth pass «Соседи» (2026-12-15): the heading is Nunito with up to three small stickers beside it; the four rows are tiles with 22px corners on the card mat (Cat post) or their status tint, with the status icon on a solid tile. Lost Pet keeps the strongest urgency cue and carries no sticker.
- Cards form a centered 2-by-2 grid on wide screens and one column on compact screens. Icons and restrained accents distinguish the types; Lost Pet has the strongest urgency cue.
- An existing ordinary-post draft appears in a separate continuation section with Continue and Delete draft actions, not as a fifth creation type. Its card says what it is and how many photos it holds («Черновик: пост о кошке, 3 фото», «Черновик: кошке нужна помощь, без фото») instead of «Статус черновика» (UX-17). Drafts stay in memory only; a reload or a closed app loses them.
- The Add tab lets the user choose a post type.
- Cat post: casual content with 1–5 photos and optional name, location, and note.
- Cat needs help: an actionable post with 1–5 photos, required location, and required help details.
- Lost Pet: creates a lost pet post shown in the feed.
- Lost Pet detail: another signed-in user can select Contact Owner to use the
  published phone number. Guests are asked to sign in before the contact event
  is recorded or the phone action proceeds.
  After the contact is revealed a sheet shows the number (selectable) with «Позвонить», «Telegram
  @…» (when the owner has one) and «Скопировать номер» («Номер скопирован»); nothing leaves the app
  until one is chosen (QA P26). The rehoming detail's «Связаться» works the same way; the separate
  Telegram button still opens Telegram directly.
- A due owner follow-up appears in app with exactly Yes and No. Yes removes the
  resolved Lost Pet from Feed and Map. The owner can find active and resolved
  Lost Pets in the existing Profile area.
- The owner can also mark a Lost Pet found directly, with confirmation, and
  reopen it from the post menu (⋮) of its detail page, after a confirmation (QA P23: there is no
  reopen button at the bottom of the page, where a stray tap used to reopen it). Found posts leave Feed and Map. Their detail
  links remain available without public contact or exact last-seen location.
- Interactions:
- permission prompts for camera/gallery.
- the ordinary-post form offers current location and a bounded, tappable Tashkent map picker.
  A chosen point is shown by its Tashkent district («Чиланзарский район», «Chilonzor tumani»,
  "Chilanzar district"), looked up on the device from simplified OpenStreetMap boundaries
  (`frontend/lib/core/location/tashkent_districts_data.dart`, ODbL); outside the districts the
  coordinates stay (QA P15). Post editing shows the same name and, besides the device location,
  offers «Выбрать на карте»: the same picker opens at the post's point and returns the new one to
  the edit form without touching a new-post draft (UX-12).
- when the current location cannot be used, every place that asks for it (Cat post and Needs help
  forms, the location picker, the Lost Pet map, post editing, the Map tab crosshair) shows one
  dialog «Не удалось определить место» that says why: the permission was refused (allow it on the
  next try), it is off for Mushukistan in the phone settings, location is off on the phone, or the
  phone could not get a fix. «Открыть настройки» opens the app's settings (or the phone's location
  switch) where that helps, not on the web; the Cat forms also offer «Выбрать на карте». A second
  refusal no longer does nothing (QA P5). On the web a refusal is kept by the browser, so the
  dialog says where to allow it there: «Браузер запретил этому сайту определять местоположение.
  Чтобы разрешить, нажмите на значок рядом с адресом сайта, включите «Геолокация» и попробуйте
  ещё раз.» (UX-13).
- tapping Lost Pet checks for a valid Uzbekistan phone number; if missing or invalid, show a Lost-Pet-specific prompt with an Edit Profile action. Saving the phone there returns to the Lost Pet (or rehoming) form with its draft; leaving Edit Profile without saving returns to Add.
- Find a new home applies the same phone check with its own requirement message before opening the existing rehoming form.
- The owner can mark a rehoming post complete directly, with confirmation, and
  reopen it from the post menu (⋮) of its detail page, after a confirmation. Rehomed posts leave Feed and remain in Profile;
  their detail links remain available without public contact information.
- The bottom navigation remains visible on the Add entry screen and is hidden in the ordinary post, needs-help, Lost Pet, and rehoming creation workflows. Back navigation remains available.
- Continue draft returns to the shared form; Delete draft asks for confirmation, resets the draft, and shows feedback.
- Back (system Back or the app bar arrow) on a Cat post, Needs help, Lost Pet, rehoming or new Forum
  topic form that has content asks «Сохранить черновик?» («Его можно продолжить позже в разделе
  «Создать».»; for the Forum «Он откроется, когда вы снова нажмёте «Создать тему».») with «Удалить
  черновик» and «Сохранить»; dismissing the dialog stays on the form. An empty form, or one that is
  publishing, closes as usual (QA P4).
- Tapping «Пост о кошке» or «Кошке нужна помощь» while a Cat post draft exists asks «Есть
  неоконченный пост» with «Продолжить черновик» and «Начать новый»; the draft used to be wiped
  without a word.
- Edge cases:
- permission denied -> show system settings guidance.
- user cancels image picker -> return to previous screen.

5.7.1 Lost Pet Create Screen
- Purpose: publish a lost pet post from the Add flow.
- Layout:
  - one to five selected cat photos
  - pet name field
  - last-seen location selected by pointing on a map
  - additional information text field
  - a notice naming the profile phone number that signed-in users will see (the profile phone is
    the consent, CONTACT_PRIVACY.md; there is no checkbox)
  - submit button
- Interactions:
  - add/remove photos
  - tap the map or use the current-location shortcut to set last-seen location; on touch screens
    one finger scrolls the form and the map moves and zooms with two fingers (a hint says so)
  - the form opens without dialogs; after a successful submit the app offers nearby alerts and
    notifications, one dialog at a time
  - submit -> lost pet appears in Feed with Lost Pet tag
- Validation:
  - profile phone number required before opening create flow
  - phone number must use Uzbekistan format shown with placeholder digits: +998 xx xxx xx xx
  - pet name required, max 100 chars
  - at least one photo required
  - maximum five photos
  - last-seen map point required
  - additional information max 2000 chars

5.7.2 Lost Pet Detail Screen
- Center the gallery, title, location/contact tiles, information, owner actions, and comments in a readable column bounded by AppWidths.readable; compact screens use normal page padding.
- Keep Edit secondary and Delete clearly destructive. Put Report in the app-bar overflow menu.
- Share (PLAN_BATCH3B 0.3): a share icon in the app bar of the Cat post (public ones, Needs help
  Design B (2026-12-13): on phones the Lost Pet, rehoming and Cat-needs-help pages have no app bar: Back, Share and the ⋮ menu are round white buttons over the photo and scroll away with it. These pages show the photo at full width, the status badge with the date, the name as a large heading, the text, hairline detail rows, and a bottom bar pinned to the screen with the contact action (or the owner action). Tablet and desktop keep the app bar.
  Warmth pass «Соседи» (2026-12-15), serious mode: on the Lost Pet and Cat-needs-help pages a full-width status band in the status colour (red with white text, amber with ink text) runs under the photo with the icon, the word and the date, and the contact action is a full-width ink button, 56 high. These pages never show stickers, the mascot or other playful elements (`SeriousMode`, guarded by a widget test). The rehoming page keeps the status badge.
  - Polish pass (2026-12-14): the Cat post page uses the same phone layout (photo on top with the round buttons, square photo). Its title is the cat's name; without a name there is no title and the page starts with the text. The Cat-needs-help page no longer repeats its badge as a title. The author row is in the body. The comment field and the last comment end above the pinned contact bar.
  included), Lost Pet (while missing), rehoming (while not resolved) and Forum topic pages shares a
  short text and the public link `https://<site>/<path>/<id>?src=share`
  («Пропал(а) {кличка}. Помогите найти:», «{кличка} ищет дом:», ««{тема}» на форуме Mushukistan:»,
  «{имя кошки или «Кошка»} на карте Mushukistan:»). The text never contains a contact. «Скопировать
  ссылку» in the ⋮ menu copies the link and says «Ссылка скопирована». Package `share_plus` (12.x,
  the newest that resolves with the project's Flutter SDK).
  Share menu (owner decision, 2026-12-16): every Share button (feed cards, the four pages, the
  published banner) opens one bottom sheet (`core/share/share_sheet.dart`, compact width): a header
  with the photo thumbnail, the name or topic title and the short link, then «История в Instagram»,
  «Telegram», «WhatsApp», «Скопировать ссылку» and «Ещё…». Telegram opens
  `https://t.me/share/url?url=<link>&text=<text>` and WhatsApp `https://wa.me/?text=<text> <link>`
  outside the app; when either cannot be opened the link is copied («Ссылка скопирована»). «Ещё…» is
  the system share sheet (the Web Share API in a browser), and a browser without one copies the
  link. «История в Instagram» shows only on Android builds with `ENABLE_INSTAGRAM_STORY=true` and a
  non-empty `INSTAGRAM_FACEBOOK_APP_ID` (see `frontend/README.md`) when Instagram is installed; never
  on the web. It draws a 1080×1920 card (`core/share/story_card.dart`): the photo cover-cropped
  with dark scrims (no photo: a dark brand background with a faint logo), the logo and
  «Mushukistan» at the top, then a coloured caption («Помогите найти», «Ищет дом», «На карте
  Mushukistan», «Форум Mushukistan»), the name or topic title and the link without `https://`,
  inside Instagram's safe area. The card is sent to Instagram's story editor; when that fails the
  link is copied. Share texts and the card use only the name or title, a photo and the link: never
  the description (free text may hold a phone number), a contact or a location.
- After a successful delete, return to the destination and show a localized success message.

5.8 Cat Post and Cat Needs Help Form
- Every photo picker (posts, lost pets, rehoming, Forum; create and edit) says «Можно до 5 фото.
- Polish pass (2026-12-14): every form uses one photo picker: a row of 80 px thumbnails with a remove button each, then a dashed add tile that shows the count and the limit («2/5»). On the Cat post form the tile opens a sheet with «Выбрать из галереи» and «Сделать фото»; the other forms open the gallery directly. Edit forms show the current photos and a «Заменить» tile. Every text field keeps its label visible, and the character counter appears only from 80% of the limit. In forms with a map, the chosen point is the design B pin with its tip on the point (red ring for a lost pet, amber for Cat needs help).
  Лишние не добавлены.» (3 for the Forum) when the picker returned more than fit; extra photos used
  to be dropped silently (QA P12, E2E-15).
- A photo that cannot be used (too large, wrong type, unreadable) is reported right under the
  photo buttons of the Cat, Lost Pet and rehoming forms, not at the end of the form, and the next
  pick clears it; screen readers announce it. Each thumbnail's remove control is a small dark
  circle (26 px) in its corner with a 48 px touch target, so it no longer hides half the photo
  (UX-11).
- A single shared form shows a type badge, purpose-specific heading, photo thumbnails with removal, optional cat name, compact location selection, and text input. Both types allow gallery and camera and require 1–5 photos. Photo processing disables duplicate picker actions.
- Cat post uses “Add a note (optional)” and allows no location. Help text explains that a location can show the post on Map. No separate location decision page or prominent “Unnamed cat” label appears.
- Cat needs help uses “What help does the cat need?” and requires both a location and nonblank help details, including for API callers. Both text types have a 2000-character maximum.
- The location control uses the existing current-location service or opens a Tashkent-bounded map picker. The selected location can be changed; Cat post location can be removed.
- The backend creates a cat record automatically; users do not match existing cats. Upload failure keeps the draft for retry. Successful publication opens the new post's page over the Feed with a localized snackbar (see Create Entry); the legacy success URL still redirects to Feed.

5.10 Feed Screen
- Purpose: browse recent Cat posts, Cat needs help requests, Lost Pets, and rehoming posts.
- Layout:
  - one lazy scrolling column, nearly full width on mobile (12px gutter, 16px from 560px) and centered at a readable maximum width on tablet/web; the header aligns with that column.
  - compact header: the «Mushukistan.» wordmark with an accent dot on phones, or the localized Feed title when the navigation rail already shows the brand; a trophy button that opens the Leaderboard (for everyone), then the notification bell for signed-in users, Login for guests.
  - horizontal, scrollable filters directly under the header: Recent, Popular, Cat needs help, Lost pets, and Adoption on mobile and desktop; Recent is visibly selected by default. The compact guest welcome card «Что здесь можно делать» follows the filters: one line each for the Map, the Forum («Форум — задайте вопрос или помогите советом», UX-04), Add, Lost pets and Adoption, then Create account.
  - tapping the selected filter keeps it selected.
  - Popular alone shows compact Today, Month, All time period chips.
  - each feed card has an author/date header, full-width photo with no card frame, an actions row (like, comments, share, and save where saving is allowed; View on Map on the right for Cat needs help and Lost Pet), then the title and text. The header ends with a ⋮ actions menu holding the same actions as the publication's detail page (owner: Edit, Delete; others: Report and, on others' Cat posts, Save / Remove from saved; moderators also Remove, and History on Cat posts); it renders nothing when the viewer has no action.
  - «Соседи» (2026-12-15) restyles the card: it is a white matted card (dark: the card tone) on the oat board with a hairline edge and 22px corners, 12px of board on each side on phones; the photo sits in a 4px mat with 18px corners; the title is Nunito; the author row (avatar, name, date and views, ⋮ menu) moves to the foot of the card under a dashed hairline. Liking a post pops the heart (1 → 1.25 → 1, 220 ms) with three small paws rising 6px (400 ms) on that card only; under reduced motion only the icon and colour change. Status badges stay straight, solid, with an icon and a word; nothing playful is placed on or next to Lost pet or Cat needs help items.
  - a card that stays at least half on screen for one second counts as a view of its post (ADR-0024). Feed cards and post pages show the latest view count the app received, without reloading; post pages show it at the end of the comments/likes bar.
  - media is cropped to fill (design B, 2026-12-13; the earlier contained photo with a blurred backdrop is gone): a square, full-bleed frame on phones (at most 420px high), and a frame with 16px corners inside the centred column on tablet/web; failed images keep the neutral frame and icon. Multiple photos have a count and compact previous/next controls (36px visual, 48px target). Only touch swipes change photos; mouse-wheel and trackpad scrolling over a photo scrolls the page (photos change with the arrows), and the detail gallery shows its arrows at every width.
- Post card contents:
  - author avatar/name with initials fallback and publication date; tapping the author opens their public profile.
  - ordinary Cat posts remain neutral, showing a useful cat name and note without a kind badge; Cat needs help uses a tinted status badge, and adds View on Map beside likes and comments when its location lies inside the Map area (the action is hidden otherwise); it opens the Map centered on the post coordinates with a tertiary focus ring.
  - Design B (2026-12-13): the view count sits in the muted author line next to the date. A liked heart is filled with the accent colour. Status posts carry a status badge by the title (solid red for Lost Pet, tinted for the others).
  - Likes everywhere (2026-12-16, ADR-0032): Lost Pet and Rehoming cards and pages, Forum topics (a small heart at the end of the list row, and under the text on the topic page) and every comment and Forum reply (a small heart next to «Ответить») have the same heart and count as Cat posts. A tap changes the heart at once; a failure puts it back and says «Не удалось сохранить лайк. Проверьте интернет и попробуйте ещё раз.» (or the server's message); an "already liked" answer counts as done. Guests go to sign-in and the like is applied after it. A card, its page and its list share one state.
  - Polish pass (2026-12-14): in the Feed the status badge sits on the photo, top left, 12 px from the edges, with a short label («Потерялся», «Нужна помощь», «Ищет дом»); the long badge under the photo is gone and screen readers still hear the full status name. Ordinary Cat posts have no badge. Below 600 px the introduction card is one row (title, «Подробнее», close) that opens in place; from 600 px it shows the full list. From 720 px the first Feed photo is the full image, not the 480 px thumbnail.
  - Lost Pet uses a restrained error accent and badge, pet name, additional information, comments, and View on Map; it opens the Map centered on the last-seen coordinates with the pet's focus ring.
  - View on Map (Lost Pet and Cat needs help) is shown only for a supported location: finite coordinates inside the Map's Tashkent bounds (`tashkentMapBounds`, edges inclusive), checked by the shared `mapSupportedLocation()`. Missing, malformed (parsed as 0,0), non-finite, or outside locations hide the action. The Map itself ignores an unsupported deep-link focus and keeps its default view instead of clamping it to the boundary, so it never marks a different place. An already open Map moves to a newly requested supported location; repeating the identical request after panning away does not recenter it (known limitation: the Map route keeps one page per path).
  - Adoption/Rehoming uses a tertiary accent and badge, pet name, additional information, and comments.
  - ordinary post actions show like/count and comments/count; other kinds only show supported actions.
  - long descriptions are limited to three lines with localized Read more / Show less controls that expand inline.
- Interactions:
  - tapping a card opens the matching ordinary-post, Lost Pet, or Adoption/Rehoming detail.
  - ordinary-post likes update optimistically, reconcile with the API, and restore the prior state on failure; guests use the authentication flow. A like in the Feed or on the post page does not reload the Feed or the page: the shared like state carries the result to both, and only the profile and leaderboard counters are refreshed (APP-07).
  - pull to refresh replaces the loaded pages with a fresh first page.
  - coming back to the app after 5 minutes or more away revalidates the Feed (and an open post, Lost Pet or rehoming page, the Forum, the inbox and the Map); after 30 minutes or more the session is also re-checked. Time away is the longer of a monotonic and a wall-clock measurement, so time the device spent asleep counts; a wall clock moved back is ignored (APP-05).
  - scrolling near the bottom requests the next server cursor; items append with identity/type deduplication. Filter and Popular period changes start a new page sequence.
- Edge cases:
  - initial loading shows quiet card placeholders; initial errors show Retry and empty filters show category-specific messages.
  - a later-page error keeps loaded cards visible with a bottom Retry; no further page request occurs after a null cursor.

5.11 Post Detail Screen
- Purpose: full Cat post or Cat needs help detail and discussion.
- Layout:
  - photo gallery, then a quiet Cat post context or a stronger Cat needs help badge
  - meaningful cat name if known, otherwise the natural contribution title
  - author, publication date, and edited state
  - compact “View on map” location action only when a location exists
  - optional note for Cat post, or “What help is needed” section for Cat needs help
  - compact like and comment counts, comments, and report action
  - owner edit/delete and moderator delete/history controls remain available
  - the moderator edit history of a post that was never edited says so («Пост ещё не редактировали.»)
- Interactions:
  - tap author -> User Profile
  - like/unlike,
  - report content,
  - owner options menu: delete post.
- A successful delete shows a localized confirmation on the destination screen; errors retain distinct error feedback.
- Edge cases:
  - post removed by moderator -> show unavailable message and navigate back.

5.12 Comments Section
- Purpose: display and add comments inside the post detail screen.
- Layout:
  - comment list rendered as nested conversation threads,
  - each comment shows author, publication date (the same localized style as posts, «вт, 8 дек.»; QA P22), content, report action, and Reply action,
  - reply composer identifies the selected parent comment and can be cancelled,
  - input box + send button; on computers (Windows, macOS, Linux, including the web app in a desktop browser) Enter sends and Shift+Enter starts a new line, while touch keyboards keep Enter as a new line
- Interactions:
  - tap comment author -> User Profile
  - submit comment,
  - reply to any comment; replies may be nested without a depth limit,
  - delete own comment via long-press/menu.
- Validation:
  - max 1000 chars; a «950/1000» counter appears from 900 characters on, so the cut is visible (QA P12).
- Edge cases:
  - rapid submit taps -> disable send until request finishes.
  - deleted post while viewing comments -> show unavailable message.

5.12.1 Lost Pet Comments Section
- Purpose: display and add comments inside the lost-pet detail screen.
- Layout and behavior:
  - same comment list and input behavior as ordinary posts.
  - comments are visible only inside the Lost Pet detail screen.

5.13a Forum (ADR-0026)
- Purpose: a reason to come back: users ask questions and someone answers them.
- Forum tab (`/forum`), top to bottom (for signed-in users the app bar has a «Мои темы» button that
  opens the Forum tab of Your activity in Profile (UX-01); the app bar has a «Правила сообщества» button that opens the
  public page `/community-guidelines` in an in-app browser view, the browser if that is not
  available, and a snackbar if neither opens):
  - design B (2026-12-13): the page has no app bar; the title «Форум» is a large heading in the page and the two buttons («Мои темы», «Правила сообщества») are round grey buttons to its right. The subtitle is no longer shown. Topics are rows separated by hairlines (title, two-line preview, a muted line with author, category, replies and time, an optional photo thumbnail); a pinned topic has a small «ЗАКРЕПЛЕНО» label. There is no forum search.
  - Polish pass (2026-12-14): below 720 px, or with large text, the two header buttons are one ⋮ menu with the text items «Мои темы» and «Правила сообщества»; from 720 px they are two labelled buttons.
  - horizontal category chips: «Все», «Здоровье и ветеринары», «Питание и уход», «Поведение и
    воспитание», «Уличные кошки», «О Мушукистане»; right after «Все», a «Без ответов» toggle (UX-07)
    that combines with the selected category: topics nobody but their author has answered, newest
    first, pinned ones left out; when there are none, «Все вопросы получили ответы. Спасибо!»;
  - topics: pinned first, then by last activity. Each item shows the category chip, a pinned badge,
    the title, a two-line preview, the author, the reply count («Пока без ответов» when none) and
    the relative time; the first photo as a thumbnail. "Load more" continues the cursor list.
  - the card «Общий чат кошатников в Telegram» when the server sends a chat link
    (`GET /forum/meta`, setting `FORUM_CHAT_URL`), placed after the first three topics (after the
    last one when there are fewer, under the empty state when there are none), so the topics are
    seen before the way out of the app (UX-06). Tapping it opens Telegram outside the app; if no
    app can open it a snackbar says so. It is announced as its own link button. No link, no card;
  - the list reloads when the user comes back to the Forum tab and it is more than 30 seconds old,
    and on a tap on the Forum tab while on it (which also scrolls to the top); pull to refresh
    works as before. The old topics stay on screen until the new page arrives; pages loaded with
    "Load more" go back to the first page (E2E-06).
  - a floating «Создать тему» button. Guests are sent to sign in. It slides away while the list
    scrolls down, so it does not cover the last topic, and comes back on scroll up; it is not shown
    while the list is empty, where the empty state's own button is the one call to action (QA P17).
  - empty states invite action, never a bare list: «Здесь пока тихо. Задайте первый вопрос о своей
    кошке.» (all) or «В этом разделе пока нет тем. Начните первую.» (a category), with a button.
- Topic page (`/forum/topics/:id`): category and pinned badge in the header area, title, author,
  time and «изменено» after an edit, full text, photos, then «Ответы» (the existing comment thread:
  threaded replies, edit window, delete, report, blocking). `?comments=1` (notifications, My
  comments, moderation) scrolls to the replies. The ⋮ menu («Ещё») offers Edit and Delete to the
  author, Pin/Unpin and Delete to moderators, and Report to other signed-in users.
- New topic (`/forum/new`): section (required), title (required, 120), text (required, 5,000), up
  to three photos. A pasted title or text over its limit is kept, and the field says «Слишком длинно:
  130 из 120 символов. Сократите, чтобы опубликовать.» instead of cutting the end (QA P12, E2E-22).
  The same in-memory draft and publication id as the other create flows; an
  uncertain outcome offers «Проверить статус публикации». After publishing the new topic opens.
  Over the hourly topic cap the form says when the next topic can be published, from the server's
  `Retry-After`: «За последний час вы создали много тем. Следующую тему можно будет опубликовать в
  14:35.» (local time, rounded up to the minute; UX-14). Without that header it says «Попробуйте
  позже». Automatic retries and countdowns elsewhere still wait at most 5 minutes.
- Edit topic (`/forum/topics/:id/edit`): section, title and text; photos cannot be changed. If the topic fails to load (offline, server error), the page says why and offers «Повторить»; a deleted topic says it is no longer available.
- Notifications: a reply in your topic, or to your comment there, reads «Новый ответ от … в теме
  «…»» (UX-02); while the topic's title is unknown, the older «… ответил(а) в вашей теме на
  форуме» / «… ответил(а) на ваш комментарий на форуме». Both open the topic at its replies.
  Their push keeps its title and names the topic in the body: «В теме «…»», uz «… mavzusida», en
  «In «…»», the title cut to 60 characters with «…» (PLAN_BATCH3B 0.1). The reply text is never
  in the push.

5.14 Leaderboard Screen
- Purpose: community ranking and engagement motivation.
- Opened from the trophy in the Feed header (no longer a tab), with a back button.
- Layout:
  - two-option segmented control: Active and Popular
  - compact period selector: Day, Week, Month, All time; Month is the default
  - Design B (2026-12-13): the period selector is a row of chips; all entries form one hairline list, the first three with a small rank badge and a taller row; the signed-in user's own row has a grey fill and the word «вы» / "you" / «siz».
  - modest emphasis for the top three users, followed by a clean list for later ranks; the board shows the top 10
  - show avatar, name, rank, and only the metric used for that ranking: posts for Active, likes for Popular
- Interactions:
  - tap user -> User Profile
- Edge cases:
  - no data yet -> friendly empty state.
  - ties -> stable ordering by earliest registration or user id.

5.15 User Profile Screen (Self)
- Purpose: manage personal profile and view contribution stats.
- Layout:
  - shared profile summary surface with large avatar, display name, short bio,. Email, phone and Telegram are not shown on the profile; they stay in Edit profile and Settings (owner decision, 2026-12-13).
  - compact stats: posts, likes received, comments. Posts and Comments open their existing activity screens and carry a small open-arrow icon so they read as tappable; Likes received is static. The comments number is the number of comments the list shows (E2E-09); a forum reply in that list says «Форум: «тема»» before its date. The posts label agrees with the number ("1 пост", "3 поста", "5 постов"; "1 post").
  - Design B (2026-12-13): the header shows the display name (the app has no @handle) with Edit profile and Settings icon buttons. Under the summary are two short buttons, «Редактировать» and «Сохранённые» (their screen-reader names are the full «Редактировать профиль» and «Сохранённые посты»).
  - Polish pass (2026-12-14): the top bar shows the title «Профиль»; the display name appears once, under the avatar. The stats use short plural nouns on one line («3 поста», «3 лайка», «3 комментария»). In «Ваши посты и объявления» every tab lists compact rows (thumbnail, title, date or status, chevron).
  - Design B (2026-12-13): below them, tabs per publication type (Cat posts, Cat needs help, Lost pets, Rehoming) with counts sit over a 3-column photo grid; this replaces the list of «Мои …» rows. A tab shows at most nine tiles and a See all link into the matching tab of Your activity; a tile opens the publication. The count is the number of loaded items («50+» when there are more). Only the open tab's list is loaded when the profile opens; each other tab loads, and then shows its count, when it is first chosen.
  - Design B (2026-12-13): a hairline list under the grid keeps the other entries: Your posts and listings (also the way to My forum topics), Adoption guide, Feedback (Beta), Moderation reports (moderators only), Support the app, and Log out. Support and Log out are no longer in the app bar.
  - Warmth pass «Соседи» (2026-12-15): the profile header sits on an oat board with the avatar (big Nunito initial on apricot) and stats; the type tabs are pills; the grid tiles are matted with rounded corners; the entries below form a grouped menu on the card mat. Behaviour, counts and loading are unchanged.
  - Your activity section: My cat posts, My Cat needs help posts, My lost pets, My rehoming posts
    and My forum topics (tab «Форум», `?tab=forum`; UX-01).
    Its row («Ваши посты и объявления» / "Your posts and listings") opens `/profile/activity` with one tab per list; opened without `?tab=`, the screen
    moves to the first tab that has something in it (one-item checks of the five lists; QA P25). A
    `?tab=` link keeps the tab it names.
  - Saved posts in its own card directly below Your activity (other users' Cat posts saved from the ⋮ menu; private list, newest saved first, route `/profile/saved-posts`).
  - Resources and account section: adoption guidance, Settings, and Feedback (Beta badge; see 5.17.3).
  - moderator-only Moderation reports section.
  - app bar: «Поддержать приложение» / "Support the app" / «Ilovani qoʻllab-quvvatlash» (formerly "Donate to author", which read as the user's own account, UX-16; icon only on compact screens), Edit Profile, and a direct «Выйти» / "Log out" button (icon only on compact screens; there is no overflow menu).
  - donation dialog identifies Sardor Muxtorov as the recipient and shows the existing support card number as selectable text with a copy action.
  - one column on phones; on wide screens, summary and actions sit side by side in a centered layout bounded by AppWidths.wide.
- Interactions:
  - tap Adoption help -> opens informational guidance about adopting a cat in Uzbekistan, including veterinary checks, identification/passport, ownership transfer, apartment/common-area rules, and official source links. The guide is public at `/adoption-guide` (the old `/profile/adoption-help` opens it too): guests reach it from a rehoming post's "Как взять кошку домой" link
  - edit profile fields,
  - tap Posts to view the user's Cat posts and Cat needs help posts,
  - tap Comments to view the user's comments,
  - open My lost pets and My rehoming posts from their existing routes,
  - logout confirmation.
- Edge cases:
  - missing or failed avatar -> initials fallback; load failure -> retry state.
  - while the profile loads (slow connection), the page is not a lone spinner: the summary shows the name, photo, email and bio the session already knows, the three counts show «–», and the activity and account entries are usable; the photo cannot be changed until the profile arrives (UX-20).

5.16 User Public Profile Screen
- Purpose: view another contributor.
- Layout:
  - same identity and stats surface as the self profile, with name, avatar, short public bio, posts, likes received, and comments. No email, phone, Telegram, language, or account internals appear.
  - Recent posts shows up to six posts as a 3-column photo grid (design B, 2026-12-13; formerly four Feed cards) and a See all action to the existing posts screen; comments open from the stat. Signed-in viewers load the preview with their session, so like and saved state on those cards are their own and a blocked pair sees no posts (docs/BLOCKING.md).
  - Polish pass (2026-12-14): the public profile uses the same header and tabbed photo grid as the own profile, without the owner's buttons. It has two tabs, Cats and Cat needs help, because there is no public per-user list of lost-pet or rehoming posts. Each tab loads when it is first opened; the privacy setting hides the grid as before.
  - on wide screens, the summary stays fixed in the left column while the recent-post list scrolls within the available viewport height; compact screens use one vertical page scroll.
  - Report and Block appear in the app bar overflow menu. The menu offers Block or Unblock depending on whether the viewer has blocked the user; both confirm with a snackbar. Blocked accounts are listed under Settings > Blocked users with an Unblock action. On a blocked user's profile the recent-posts section says «Вы заблокировали этого пользователя. Его публикации и комментарии от вас скрыты.» with an «Разблокировать» button, instead of «Постов пока нет.» under the post counter (E2E-12).
  - one column on phones; on wide screens, identity/stats and recent posts sit side by side within AppWidths.wide.
- Interactions:
  - open posts and comments from stats when public activity is enabled; tap a post card for its existing detail route.
  - Report opens the existing report route. Block retains its sign-in requirement and confirmation; Unblock needs no confirmation.
- Privacy:
  - when public activity is disabled, the profile remains visible, the activity stats do not navigate, and a calm private-activity state replaces the preview. No preview request is sent when privacy is already known.
  - a privacy response during a preview request also suppresses previews and navigation.

5.17 Edit Profile Screen
- Purpose: update display name, phone number, Telegram username, bio, and avatar.
- Layout:
  - a centered form no wider than AppWidths.readable, with comfortable mobile padding.
  - compact profile-photo surface with an 88px avatar, initials fallback, and one Change photo action.
  - Change photo opens a Material source sheet for gallery or camera; a selected photo previews immediately.
  - Personal information groups name, optional Uzbekistan phone, Telegram username, and multiline bio.
  - Save changes is the primary action, beside Cancel on wide screens and full width on mobile.
- Save changes is disabled until a field or avatar changes, and becomes disabled again if text values are restored to their initial values. The empty Bio field has no example placeholder.
- Validation:
  - name max 100,
  - phone number optional, owner-only for MVP and must be an Uzbekistan number, shown with placeholder digits: +998 xx xxx xx xx. It may be typed with +998, with 998 and no plus, or as the local nine digits («90 777 11 22»); spaces, dashes and brackets are ignored, and it is saved as `+998 XX XXX XXXX` (E2E-17),
  - Telegram username is 5–32 letters, numbers, or underscores; a leading @ is removed before saving,
  - bio max 1000,
  - avatar type/size constraints from media policy.
- Edge cases:
  - back or Cancel with unsaved text or avatar changes asks whether to discard them.
  - avatar uploads before profile details. If the avatar saves but details fail, keep the form, refresh profile data, and retry details without uploading that avatar again.
  - save conflict/network failure -> keep unsaved details and retry option.
- Successful Save changes returns to Profile with a localized confirmation.

5.17.1 Settings Screen
- Purpose: manage application preferences.
- Layout:
  - theme selector
  - language selector: «Русский», «Oʻzbekcha», «English» (each by its own name)
  - privacy toggle: allow other people to view my posts and comments
  - Notifications entry leading to grouped notification preferences
  - Account Security entry
  - About account entry
  - Save changes bar pinned to the bottom of the screen; it slides in only while theme, language or privacy edits are pending and slides out when they are saved or undone
- Interaction:
  - theme and language changes remain pending until the user taps Save changes.
  - saving updates the app locale immediately and persists the language preference and activity privacy preference to the authenticated user's profile.
  - successful save returns the user to Profile.
  - opening Notifications, Account Security, or About account first uses the existing discard-changes confirmation when theme, language, or privacy edits are pending.
  - notification preferences are reached through Profile -> Settings -> Notifications. The former `/notifications/settings` link redirects to this page.

5.17.2 About Account Screen
- Purpose: show account metadata that is not part of the main profile summary.
- Layout:
  - registration date, localized with the year («8 дек. 2026 г.», "Dec 8, 2026"; QA P22)
  - account email
  - account phone number
  - linked Privacy Policy and Terms of Service summaries. The privacy summary is in plain words, without
    "SDK", "crash SDK", "AI-функций" or "оператор" (UX-21): what is stored, no ads or third-party
    tracking or crash tools and no AI, the optional statistics service (PostHog) without email or
    name, Android notifications through Firebase after permission, and limited contact views. The
    policy itself is the reference.
  - clickable account deletion explanation
- Interaction:
  - tapping Privacy Policy opens the in-app Privacy Policy screen.
  - tapping Terms of Service opens the in-app Terms of Service screen.
  - both screens open in the app's language (QA P3). Russian and Uzbek are translations of the
    English original (`frontend/lib/features/legal/presentation/screens/legal_documents_ru.dart`,
    `legal_documents_uz.dart`); the screen says so and a button shows the English original. A
    change to the English text must be made in all three, with the same version (a test checks the
    versions and the section shape). The static web page `/privacy` stays English.
  - tapping Account deletion opens a confirmation dialog.
  - the confirmation dialog disables the final delete action for 5 seconds.
  - the dialog says the same as the explanation (E2E-20): the account is deleted and the user
    signed out; posts, topics, comments and listings are hidden and anonymized; some anonymized
    records may be kept for moderation and safety; this cannot be undone.
  - confirming deletion deactivates the account through the backend and signs the user out.
    The app then shows the Feed with «Аккаунт удалён.» (not the "session expired" message).
- Navigation:
  - Profile -> Settings -> About account.

5.17.3 Feedback Screen (Beta)
- Purpose: let a signed-in user send a bug report, feature suggestion, or other feedback to the developer.
- Entry: Profile -> Resources and account -> Feedback (localized: Обратная связь / Feedback / Fikr-mulohaza) with a small Beta badge, directly below Settings. It exists only on the user's own Profile, never on public profiles. Route: `/profile/feedback`.
- Layout (one column, bounded by AppWidths.readable):
  - heading "Help improve Mushukistan" and a short friendly description.
  - category choice as three icon chips: Bug report, Feature suggestion, Other feedback. A category is required; there is no preselected default so reports are not mislabeled.
  - multiline message field, 10-2,000 characters (trimmed), with a character counter and inline validation.
  - Send feedback button; while sending it shows a spinner, is disabled, and the form is read-only, so repeat taps cannot duplicate a submission.
- Success: the form is replaced by a calm confirmation ("Thank you! Your feedback helps us improve Mushukistan.") with a Back to Profile action.
- Errors (inline banner above the button; the draft is always kept so the user can retry): network failure, expired session (the user is asked to sign in again), rate limit (3 per hour per user), and a generic fallback.
- Leaving with unsent text asks for confirmation using the shared unsaved-changes dialog; an empty form closes silently.
- Platform (`web` or `android`) and the optional build-time `MUSHUKISTAN_APP_VERSION` define are attached to the submission. No device identifiers or other data are collected.

5.18 Report Content Screen
- Purpose: submit moderation report.
- Layout:
  - target summary card
  - reason input
  - optional metadata field (text)
  - submit button
- Interactions:
  - submit report -> confirmation page «Жалоба отправлена.» with «Вернуться» (back to the page the
    report was sent from: the topic, post, comment thread or profile) and «Лента» (the Feed root)
    (UX-08). A report page opened by its address has only «Лента». Android Back returns to the
    content without sending the report again.
- Edge cases:
  - already reported recently -> show duplicate warning.

5.19 Moderator Reports List Screen (Moderator Only)
- Purpose: triage open/processed reports.
- Layout:
  - filters: open/resolved/dismissed
  - report cards with target type, a two-line excerpt of the reported content (the preview the list
    already returns: post or comment text, topic title, pet, cat or user name; not shown for removed
    or unavailable content, UX-18), reason, timestamp, reporter
- Interactions:
  - open report detail,
  - pagination/infinite scroll.
- Edge cases:
  - target already deleted -> mark with badge.

5.20 Moderator Report Detail Screen (Moderator Only)
- Purpose: inspect and resolve a report.
- Layout:
  - full report metadata
  - target preview
  - actions: Resolve, Dismiss, Remove Content, Suspend User (if needed)
  - optional moderator note
- Interactions:
  - perform action with confirmation dialog.
- Edge cases:
  - concurrent handling by another moderator -> refresh and show conflict message.

6. Interaction and State Standards
----------------------------------
- All network actions show clear pending state.
- Submit buttons disabled while request in progress.
- Use optimistic updates only for likes; rollback on failure.
- For destructive actions (delete/suspend), require confirmation dialog.
- Toast/snackbar messaging for success/failures should be concise and user-readable.
- A validation message shown after Publish goes away as soon as its field is fixed (UX-15): the Cat post and Cat needs help form drops «Добавьте хотя бы одно фото», the missing-location and the missing-help-text message once that part is filled in; the Lost Pet, rehoming and Forum topic forms re-check a field with an error while it is edited.

7. Edge Cases and Error UX Matrix
---------------------------------
7.1 Authentication
- Expired token -> force logout and redirect to Login with message (section 5.1: over the page,
  which comes back after signing in; at start-up the app continues as a guest with a snackbar).
- Invalid token -> clear token and re-authenticate.
- Unverified password account -> route to Verify Email screen and provide resend action.

7.2 Location
- Permission denied -> explain feature impact and show fallback mode.
- GPS timeout -> allow manual map placement.

7.3 Uploads
- Image too large -> immediate validation error.
- Unsupported format -> clear error with accepted formats.
- Network interruption -> retry with preserved form data.

7.4 Moderation
- Report target missing -> show "content no longer available".
- Moderator action failure -> keep pending state and allow retry.

7.5 Pagination
- End of list -> show "No more items" indicator.
- Duplicate item from race condition -> de-duplicate by id client-side.

8. Accessibility and Localization
---------------------------------
- Minimum touch target size: 48dp.
- Color contrast follows Material accessibility guidance.
- Provide text alternatives for icons.
  The photo gallery arrows on post, lost-pet and rehoming pages are named «Предыдущее фото» /
  «Следующее фото» (QA P21).
  A comment's ⋮ menu is named «Действия с комментарием» / "Comment actions" / «Izoh amallari»,
  not the post menu's name.
  The comments and Forum replies section is a screen-reader container whose parts are separate
  nodes: the title is a heading, and the reply box can be focused on its own even when there are no
  replies yet (E2E-18).
  A Feed card's view count is announced as «Просмотры: 12» in its place in the card; its tooltip
  is not part of the card's name, so cards no longer start with «Просмотры» (E2E-18).
- Russian text field counters name the real count («Остался 91 символ»): the app replaces the one
  wrong string in Flutter's Russian bundle, which said «Остался 1 символ» for 21, 31 ... 91.
- Support dynamic text scaling without layout breakage.
- MVP languages: English, Russian, and Uzbek (EN / RU / UZ).
- Every visible text, including field hints, comes in the app's language: the pet name field's example is
  «Например, Барсик» / "For example, Mittens" / «Masalan, Barsik».
- The web loading screen (`web/index.html`, texts set by `web/flutter_bootstrap.js`) speaks Russian,
  Uzbek or English: the first of these in the browser's languages, otherwise Russian (the app's
  default). It cannot read the language chosen in the app, which is stored encrypted.
- The map credit's (i) button and its close button are named in the app's language («Источники карты» /
  "Map credits" / «Xarita manbalari»; «Скрыть источники карты»), not flutter_map's "Attributions".

9. Performance UX Targets
-------------------------
- Initial app shell visible quickly with skeleton state.
- Use thumbnails in list/map cards to reduce bandwidth.
- Avoid heavy animations; prioritize smooth scrolling and map interactions.

10. MVP Screen Inventory Checklist
----------------------------------
Required screens:
- Auth Gate
- Login
- Register
- Verify Email
- Forgot Password / Reset Password
- Map
- Create Entry
- Cat Post / Cat Needs Help Form
- Ordinary Post Map Picker
- Feed
- Post Detail
- Forum, Forum Topic, New / Edit Topic
- Leaderboard
- Profile (self)
- Public User Profile
- Edit Profile
- Report Content
- Moderator Reports List
- Moderator Report Detail

Notifications
-------------
- The authenticated Feed app bar contains a bell with an unread badge. The inbox lists newest first, shows unread state and time, supports load more, and has an explicit Mark all as read action.
- Each comment or reply row says where it happened (UX-02): «Новый ответ от {имя} в теме «{тема}»», «Новый комментарий от {имя} к «{кличка или имя кошки}»», «Новый ответ от {имя} на ваш комментарий»; under it the first 120 characters of the comment in quotes (two lines at most), then the date. When the target is gone or unnamed, the row keeps the older wording without a title and without the quote.
- The Notification Center is the inbox only; its app bar has no settings gear. Preferences belong under Profile -> Settings -> Notifications.
- An empty inbox says what will appear there: replies to the user's posts and comments, lost pets nearby and messages from moderators.
- A «Модератор удалил …» notice opens a sheet (QA P9): the removed item's name (topic title, pet or cat name), «Модератор удалил эту публикацию, потому что она нарушает правила.», «Причина: …» when the moderator chose one, and «Правила», which opens the public Community Guidelines page in an in-app browser view. The moderator is never named. Tapping a removal push opens the inbox with this sheet.
- Moderators removing someone else's publication (Feed menu, detail pages, Forum topic, report decision «Удалить») choose a reason in the confirmation: the report form's categories, with the report's own category preselected; «Удалить» stays disabled until one is chosen. On the report page the Russian confirmation names the content in the right case and gender: «Удалить тему?», «Тема «…» будет скрыта из обычного просмотра…» (not «Удалить: Тема на форуме?»). The owner deleting their own publication is not asked.
- A suspended user who signs in, or whose session is refused, reads that a moderator suspended the account for breaking the community rules and where to write if it is a mistake.
- Tapping a comment or reply opens its post (or Forum topic) at the existing comments section. Tapping a nearby Lost Pet opens its detail. A due follow-up push opens Feed so the existing persisted follow-up listener can present the due question. An inactivity push opens Feed, not an empty inbox. Unavailable content is handled without an external URL. While the target loads, the tapped row shows a small spinner and further taps are ignored, so one tap opens one page.
- Profile -> Settings -> Notifications (Android only) is a settings page. When the Android notification permission is off, a banner «Уведомления выключены в настройках телефона» offers «Включить». Five switches save immediately (optimistic, rolled back with a message on failure): comments on my posts, replies to my comments, reminders about my lost-pet and rehoming posts, nearby lost pets, and an inactivity reminder (all on by default except nearby). If push delivery is unavailable while permission is granted, one warning line says so. There is no map, point control or save button. On the web and other platforms the entry is hidden and its route redirects to Settings; the inbox works everywhere.
- Nearby Lost Pet alerts use only the last authorized device location after a separate, explicit privacy disclosure and consent, plus Android location permission. The point is private, replaced on authenticated foreground launch/resume, and matched at a fixed 500 m. There is no map selection, fallback Tashkent position, background permission, continuous tracking, or location history. Turning the «Пропавшие питомцы рядом» switch on shows the location disclosure, then asks for location permission; if it is denied the switch stays off and «Открыть настройки геолокации» is offered. Turning it off withdraws consent and deletes the stored point. Missing/revoked permission, disabled location services, withdrawal, and an invalid or unavailable fix clear the point and stop matching when the authenticated app next connects. Offline deletion is retried on a later active resume; a server cannot observe an offline OS permission change. One account retains one point, from the last consenting Android device; device consent is scoped to that account on that installation. Browser activity never uploads or clears an Android point.
- A first Android push request follows a localized one-time disclosure on authenticated launch; denial does not disable the inbox. OS permission status is independent of Firebase configuration. If push is unavailable, the status screen says so. Web has the inbox without browser push or Android-only actions.

11. Out of Scope for MVP UI
---------------------------
- Web Push and iOS push
- In-app chat/direct messages
- Offline mode synchronization UI
- Web layouts
- AI matching confidence visualization

Change Log
----------
- 2026-07-23: Initial MVP UI/UX architecture document.
- 2026-12-02: Forum tab replaces the Leaderboard tab; the Leaderboard opens from the Feed header trophy (ADR-0026).

