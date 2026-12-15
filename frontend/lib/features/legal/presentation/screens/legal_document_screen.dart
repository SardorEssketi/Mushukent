import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/language_controller.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/app_back_button.dart';

part 'legal_documents_ru.dart';
part 'legal_documents_uz.dart';

enum LegalDocumentType {
  privacyPolicy,
  termsOfService,
}

/// Terms and Privacy in the app's language (QA P3). Russian and Uzbek are translations of the
/// English original, which stays one tap away.
class LegalDocumentScreen extends ConsumerStatefulWidget {
  const LegalDocumentScreen({
    required this.documentType,
    super.key,
  });

  final LegalDocumentType documentType;

  @override
  ConsumerState<LegalDocumentScreen> createState() =>
      _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends ConsumerState<LegalDocumentScreen> {
  var _showOriginal = false;

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final language = ref.watch(appLanguageProvider);
    final translated = language != AppLanguage.english;
    final document = _documentFor(
      widget.documentType,
      _showOriginal ? AppLanguage.english : language,
    );

    final theme = Theme.of(context);
    // Long-form reading text: Ink 2 with open line spacing.
    final body = theme.textTheme.bodyLarge?.copyWith(
      height: 1.5,
      color: AppColors.of(context).bodyText,
    );
    return Scaffold(
      appBar: AppBar(
        // Linked from sign-in, the terms update and About account; opened by
        // its address, Back leads to the Feed.
        leading: const AppBackButton(fallbackLocation: '/feed'),
        title: Text(document.title),
      ),
      body: Center(
        child: AppContentWidth(
          maxWidth: AppWidths.readable,
          child: ListView(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screen, vertical: AppSpacing.xl),
            children: [
              Semantics(
                header: true,
                child: Text(
                  document.title,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _showOriginal
                    ? 'Effective date: ${document.version}'
                    : strings.legalEffectiveDate(document.version),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (translated) ...[
                const SizedBox(height: AppSpacing.md),
                if (!_showOriginal)
                  Text(
                    strings.legalTranslationNote,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.of(context).bodyText,
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('legal-language-toggle'),
                    // A link: ink with an underline.
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: theme.colorScheme.onSurface,
                      textStyle: theme.textTheme.labelLarge?.copyWith(
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    onPressed: () =>
                        setState(() => _showOriginal = !_showOriginal),
                    child: Text(_showOriginal
                        ? strings.legalShowTranslation
                        : strings.legalShowOriginal),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
              for (final section in document.sections) ...[
                if (section.heading != null) ...[
                  Semantics(
                    header: true,
                    child: Text(
                      section.heading!,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                ...section.paragraphs.map(
                  (paragraph) => Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Text(paragraph, style: body),
                  ),
                ),
                if (section.bullets.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final bullet in section.bullets)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // A quiet list dot; the text carries the meaning.
                                ExcludeSemantics(
                                  child: Text('•', style: body),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(bullet, style: body),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

_LegalDocument _documentFor(
  LegalDocumentType documentType,
  AppLanguage language,
) =>
    switch ((documentType, language)) {
      (LegalDocumentType.privacyPolicy, AppLanguage.russian) =>
        _privacyPolicyRu,
      (LegalDocumentType.privacyPolicy, AppLanguage.uzbek) => _privacyPolicyUz,
      (LegalDocumentType.privacyPolicy, _) => _privacyPolicy,
      (LegalDocumentType.termsOfService, AppLanguage.russian) =>
        _termsOfServiceRu,
      (LegalDocumentType.termsOfService, AppLanguage.uzbek) =>
        _termsOfServiceUz,
      (LegalDocumentType.termsOfService, _) => _termsOfService,
    };

/// Every version of a document, for tests that keep the translations in step with the English.
@visibleForTesting
List<({String language, String version, List<int> shape})> legalDocumentShapes(
  LegalDocumentType type,
) =>
    [
      for (final language in AppLanguage.values)
        (
          language: language.name,
          version: _documentFor(type, language).version,
          shape: [
            for (final section in _documentFor(type, language).sections) ...[
              section.heading == null ? 0 : 1,
              section.paragraphs.length,
              section.bullets.length,
            ],
          ],
        ),
    ];

class _LegalDocument {
  const _LegalDocument({
    required this.title,
    required this.version,
    required this.sections,
  });

  final String title;
  final String version;
  final List<_LegalSection> sections;
}

class _LegalSection {
  const _LegalSection({
    this.heading,
    this.paragraphs = const [],
    this.bullets = const [],
  });

  final String? heading;
  final List<String> paragraphs;
  final List<String> bullets;
}

const _termsOfService = _LegalDocument(
  title: 'Terms of Service',
  version: '2026-10-15',
  sections: [
    _LegalSection(
      paragraphs: [
        'By creating an account, you accept these Terms and the Privacy Policy.',
        'Mushukistan is a social platform and interactive map for street cats in Tashkent. It is not an emergency service, veterinary service, rescue organization, or government service.',
      ],
    ),
    _LegalSection(
      heading: 'Who operates Mushukistan',
      paragraphs: [
        'Mushukistan is operated by Sardor Muxtorov, an individual developer.',
        'Contact: sardor.datascience@gmail.com.',
      ],
    ),
    _LegalSection(
      heading: 'Eligibility',
      paragraphs: [
        'Eligibility: Users must be at least 16 years old or have legally valid parent/guardian consent.',
      ],
    ),
    _LegalSection(
      heading: 'Your account',
      paragraphs: [
        'You are responsible for your account credentials and for all content you submit.',
        'You may delete your account from Settings.',
      ],
    ),
    _LegalSection(
      heading: 'Your content',
      paragraphs: [
        'You may submit content only if you own it or have permission to use it. You grant Mushukistan a limited license to host, store, resize, display, transmit, moderate, remove, and otherwise use your content only to operate and improve the service.',
        "You remain responsible for making sure your content does not violate another person's privacy, copyright, trademark, publicity rights, or other rights.",
      ],
    ),
    _LegalSection(
      heading: 'Location and public information',
      paragraphs: [
        'Mushukistan uses location information for map, nearby cats, cat sightings, places, and lost-pet features.',
        'Some information you submit may be public, including cat photos, cat sighting descriptions, cat locations, comments, public profile summaries, lost-pet photos, and lost-pet last-seen locations. Contact details you approve are not public: they are shown only to signed-in users, as described in the contact section.',
        "Lost-pet and adoption or rehoming posts share the phone number (and Telegram username, if any) copied from your profile when you publish them; publishing such a post is your agreement to that, and later changes to your profile do not change posts already published. They are shown only to signed-in Mushukistan users. Visitors who are not signed in never see them, and they are not shown in lists, feeds, maps or notifications. In the current app a signed-in user sees them after tapping Contact Owner; older app versions may show them as soon as the post is opened. Each user can view only a limited number of owners' contacts per day and per week (currently 15 and 40; the operator may change these limits). Mushukistan records which signed-in user viewed which post's contact and when, without storing the contact itself in that record.",
      ],
    ),
    _LegalSection(
      heading: 'Prohibited conduct',
      bullets: [
        'Submit illegal, harmful, abusive, hateful, sexually explicit, exploitative, threatening, harassing, misleading, spam, malware, privacy-invasive, or copyright-infringing content.',
        "You must not publish another person's private information, image, phone number, address, or location without permission.",
        'Encourage animal cruelty or unsafe behavior.',
        "Interfere with Mushukistan's security, infrastructure, API, or moderation systems.",
        'Impersonate another person or misrepresent your connection to another person or organization.',
        'Use automated scraping, spam, or abusive automation.',
      ],
    ),
    _LegalSection(
      heading: 'Moderation and enforcement',
      paragraphs: [
        'Mushukistan may remove content, resolve reports, suspend users, or disable accounts to protect users, animals, the service, or legal compliance.',
        'Reports are reviewed within 7 days. Urgent safety, illegal-content, privacy, or animal-cruelty reports may be prioritized when feasible.',
      ],
    ),
    _LegalSection(
      heading: 'Copyright',
      paragraphs: [
        'You may upload only content that you own or are authorized to share. Copyright owners may request removal by contacting sardor.datascience@gmail.com.',
        'Accounts with 3 valid copyright strikes may be suspended or terminated. Appeals may be sent to sardor.datascience@gmail.com and are reviewed within 7 days.',
      ],
    ),
    _LegalSection(
      heading: 'Third-party services',
      paragraphs: [
        'Mushukistan may rely on third-party services for infrastructure, media storage, authentication, maps, and place data. These include DigitalOcean, Cloudflare R2 when configured, Google Sign-In when chosen by the user, OpenStreetMap map/place data, and PostHog analytics when configured by the operator.',
      ],
    ),
    _LegalSection(
      heading: 'No warranties and liability',
      paragraphs: [
        'Mushukistan is provided as-is. Availability, map accuracy, place data, and user content are not guaranteed.',
        'To the maximum extent permitted by law, Mushukistan and its operator are not liable for indirect, incidental, consequential, special, punitive, or exemplary damages.',
      ],
    ),
    _LegalSection(
      heading: 'Governing law',
      paragraphs: [
        'These Terms are governed by the laws of the Republic of Uzbekistan.',
        'Any dispute shall be resolved by the competent courts of the Republic of Uzbekistan.',
      ],
    ),
  ],
);

const _privacyPolicy = _LegalDocument(
  title: 'Privacy Policy',
  version: '2026-10-30',
  sections: [
    _LegalSection(
      paragraphs: [
        'This Privacy Policy explains how Mushukistan collects, uses, stores, shares, and deletes personal data. It applies to the Mushukistan Android app and web app.',
      ],
    ),
    _LegalSection(
      heading: 'Who is responsible for your data',
      paragraphs: [
        'Operator/controller: Sardor Muxtorov, an individual developer.',
        'Contact: sardor.datascience@gmail.com.',
        'Mushukistan collects only the data needed to operate a social map for street cats in Tashkent.',
      ],
    ),
    _LegalSection(
      heading: 'Account data',
      bullets: [
        'Email address.',
        'Password hash for password accounts.',
        'Google Sign-In email/name when Google Sign-In is used.',
        'Registration time, last login time, coarse last-active time, preferred language, and accepted legal-document version.',
      ],
    ),
    _LegalSection(
      heading: 'Profile and content data',
      bullets: [
        'Name, avatar URL, phone number, bio, and public activity visibility preference.',
        'Cat sightings, cat photos, cat profile information, descriptions, comments, likes, reports, lost-pet posts, lost-pet photos, and lost-pet additional information.',
      ],
    ),
    _LegalSection(
      heading: 'Location and contact data',
      bullets: [
        'Current location when used for nearby search.',
        'Observation location when attached to a post.',
        'Cat canonical location, place-search location, and lost-pet last-seen location.',
        'Your last device location is stored privately for Lost Pet alerts within 500 m only after separate explicit privacy consent and Android location permission. It refreshes on foreground launch/resume without background tracking or location history. Withdraw consent under Profile -> Settings -> Notifications -> Lost pets nearby; withdrawal or revoked permission clears the point when the authenticated app next connects.',
        "Lost-pet and adoption/rehoming posts require a phone number in your profile. When you publish such a post, your profile phone number (and Telegram username, if you added one) is copied into the post; publishing it is your agreement to share them this way, and the form names the number before you publish. The copy stays with the post: changing or removing the phone or Telegram in your profile later does not change posts you have already published. To stop sharing them, edit the number on a lost-pet post, or resolve or delete the post. They are shown only to signed-in Mushukistan users. Visitors who are not signed in never see them, and they are not shown in lists, feeds, maps or notifications. In the current app a signed-in user sees them after tapping Contact Owner; older app versions may show them as soon as the post is opened. Each user can view only a limited number of owners' contacts per day and per week (currently 15 and 40; the operator may change these limits). Mushukistan records which signed-in user viewed which post's contact and when, without storing the contact itself in that record.",
      ],
    ),
    _LegalSection(
      heading: 'Technical and security data',
      paragraphs: [
        'Mushukistan processes API request metadata used for authentication, rate limiting, abuse prevention, security, troubleshooting, and operational logs.',
        "The Mushukistan apps do not include analytics SDKs, advertising SDKs, crash reporting SDKs, or AI features, and Firebase Analytics collection is disabled in the Android app. Separately, the Mushukistan server can optionally send usage data to PostHog (server-side analytics) when the operator configures it; if it is not configured, nothing is sent. When enabled, it receives event names such as post created, comment created, post liked, report submitted, profile updated, password changed and owner contacted, simple counts such as the number of photos, a pseudonymous account ID (a random identifier, not your email or name) together with your interface language and whether the account is a moderator, so that events can be linked to an account, and health-check log lines. Email addresses, names, phone numbers, Telegram handles, passwords, post text and photos are not sent, automatic error reports are turned off, and PostHog is told not to derive a location. Android notifications use Firebase Cloud Messaging (Google) after device notification permission is granted. The web app has an in-app inbox but no browser push.",
        'Android notification device tokens are encrypted at rest; token hashes support deduplication. Delivery retries are bounded, and full tokens are not placed in normal logs or public profiles.',
        "Post views: when you open a post, or a post's card stays on your screen in the feed for about a second, Mushukistan records that your account viewed it, so each person is counted once in the post's view count. If you are not signed in, the app sends a random identifier created on your device instead; it is not linked to your name, account, or device hardware, and the server stores only a keyed one-way hash of it. Other users see only the total number of views.",
      ],
    ),
    _LegalSection(
      heading: 'Photos and media',
      paragraphs: [
        'Photos are validated, resized, compressed, thumbnailed, and processed without preserving EXIF metadata.',
        'Binary image files are stored in Cloudflare R2 when configured, or in local media storage during development. PostgreSQL stores media URLs.',
      ],
    ),
    _LegalSection(
      heading: 'How Mushukistan uses data',
      bullets: [
        'Create and manage accounts.',
        'Authenticate users and verify email addresses.',
        'Publish and display user content.',
        'Show nearby cats, places, and map content.',
        'Operate lost-pet contact features.',
        'Enable comments, likes, reports, moderation, and account settings.',
        'Store comment, reply, and nearby Lost Pet inbox events and their read state; send Android pushes through Firebase Cloud Messaging when permitted and enabled.',
        'Comments, replies, pet follow-ups, and inactivity reminders are enabled automatically, including previously disabled category choices. Inactivity is push-only, once after seven full days away. Android permission is required for push; the inbox works without it.',
        'Prevent abuse, rate-limit requests, secure the service, and comply with legal obligations.',
      ],
    ),
    _LegalSection(
      heading: 'Public information',
      paragraphs: [
        'Some information may be visible to other users or visitors, depending on the feature and account settings. Public information may include cat sightings, photos, descriptions, cat locations, comments, public profile summaries, lost-pet photos, and lost-pet last-seen locations. Contact details are not public; they are shown only to signed-in users, as described in Location and contact data.',
      ],
    ),
    _LegalSection(
      heading: 'Third-party services',
      bullets: [
        'DigitalOcean for hosting and database infrastructure.',
        'Cloudflare R2 for uploaded media and object metadata when configured.',
        'Google when a user chooses Google Sign-In.',
        'OpenStreetMap for map tiles and map/place data.',
        'Google Firebase Cloud Messaging for Android push delivery when configured and permitted. Web Push is not used.',
        'PostHog for server-side product usage analytics, only when configured by the operator.',
        'Email provider: not configured in the verified repository.',
        'Backup provider: not configured in the verified repository.',
      ],
    ),
    _LegalSection(
      heading: 'Cookies and browser storage',
      paragraphs: [
        'The Android app does not use cookies.',
        "The web app does not intentionally set advertising, analytics, or tracking cookies. The web app may use browser storage through the Flutter secure storage integration to keep the user's access token for authentication. It also stores a random viewer identifier used only to count each visitor once in post view counts.",
      ],
    ),
    _LegalSection(
      heading: 'Retention and deletion',
      paragraphs: [
        'Active account and content data is retained while the account/content remains active.',
        'Account deletion anonymizes and deactivates the account, disables login, removes authentication credentials and profile personal data, deletes likes and the records of which posts the user viewed (view totals stay), removes account-related blocking records, removes affected leaderboard cache entries, hides and anonymizes user-owned posts, comments, lost-pet posts, and adoption/rehoming posts, clears copied contact details, and attempts best-effort media cleanup.',
        'Account deletion also removes Android device push tokens, notification preferences, private alert point, last-active/reminder state, and received inbox rows. Notifications received by others no longer identify the deleted actor.',
        'Some non-public or anonymized records may remain where needed for service integrity, moderation, safety, abuse prevention, or legal compliance. The verified repository does not define a guaranteed automatic deletion period for all retained records.',
        'Backups are not configured in the verified repository. If backups are enabled later, backup retention and deletion schedules must be documented before production release.',
      ],
    ),
    _LegalSection(
      heading: 'Your rights and choices',
      paragraphs: [
        'Users can delete their Mushukistan account directly inside the app: Settings -> About account -> Delete account.',
        'Users who cannot access the app can start account deletion from https://mushukistan.uz/delete-account and confirm deletion through a time-limited email link.',
        'Users may request access, correction, deletion, restriction, objection, portability, and withdrawal of consent where applicable by contacting: sardor.datascience@gmail.com.',
      ],
    ),
    _LegalSection(
      heading: 'International processing',
      paragraphs: [
        "Data may be processed outside the user's country by service providers such as DigitalOcean, Cloudflare, Google, and OpenStreetMap. Mushukistan should use provider data-processing terms or data-processing agreements where available.",
      ],
    ),
    _LegalSection(
      heading: 'Security',
      paragraphs: [
        'Mushukistan uses authentication, rate limiting, image validation, EXIF stripping, structured storage, and access controls to protect the service and user data. No system can be guaranteed completely secure.',
        'If you ask to reset your password, we email you a link that works once and expires after one hour; we keep a record that a reset was requested (time and whether it was used) for up to 24 hours, then delete it.',
      ],
    ),
  ],
);
