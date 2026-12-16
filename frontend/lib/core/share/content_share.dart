import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analytics/app_analytics.dart';
import '../config/app_environment.dart';
import '../localization/app_strings.dart';
import '../navigation/new_publication.dart';
import '../network/mushukistan_api.dart';
import '../theme/app_design_tokens.dart';
import '../widgets/app_components.dart';
import 'instagram_story.dart';
import 'share_sheet.dart';
import 'story_card.dart';

export 'share_sheet.dart' show ShareChannel;

/// What can be shared (PLAN_BATCH3B 0.3). [event] is the closed `target` value of the
/// share events; [path] the public web path of the page.
enum ShareTarget {
  post('post', 'posts'),
  lostPet('lost_pet', 'lost-pets'),
  adoptionPost('adoption_post', 'adoption-posts'),
  forumTopic('forum_topic', 'forum/topics');

  const ShareTarget(this.event, this.path);

  final String event;
  final String path;
}

/// One publication as it is shared: the short [text] sent with the link, the [title] (a name
/// or topic title) and a photo for the sheet's header and the Instagram Story card.
///
/// Built only from public fields through the factories below: never from a description (free
/// text may hold a phone number), a contact or a location (docs/CONTACT_PRIVACY.md). The
/// owner's own detail response carries their phone and Telegram; nothing here reads them.
class ShareContent {
  const ShareContent({
    required this.target,
    required this.id,
    required this.text,
    required this.title,
    this.photoUrl,
    this.thumbUrl,
  });

  factory ShareContent.post(PostSummary post, AppStrings strings) {
    final name = _nonEmpty(post.cat.name);
    return ShareContent(
      target: ShareTarget.post,
      id: post.id,
      text: strings.sharePostText(name),
      title: name ?? strings.shareStoryUnnamedCat,
      photoUrl: _nonEmpty(post.photoUrl),
      thumbUrl: _nonEmpty(post.thumbUrl) ?? _nonEmpty(post.photoUrl),
    );
  }

  factory ShareContent.lostPet(LostPetData pet, AppStrings strings) =>
      ShareContent(
        target: ShareTarget.lostPet,
        id: pet.id,
        text: strings.shareLostPetText(pet.petName),
        title: pet.petName,
        photoUrl: _nonEmpty(pet.photoUrl),
        thumbUrl: _nonEmpty(pet.thumbUrl) ?? _nonEmpty(pet.photoUrl),
      );

  factory ShareContent.adoptionPost(
          AdoptionPostData post, AppStrings strings) =>
      ShareContent(
        target: ShareTarget.adoptionPost,
        id: post.id,
        text: strings.shareRehomingText(post.petName),
        title: post.petName,
        photoUrl: _nonEmpty(post.photoUrl),
        thumbUrl: _nonEmpty(post.thumbUrl) ?? _nonEmpty(post.photoUrl),
      );

  factory ShareContent.forumTopic(ForumTopicData topic, AppStrings strings) {
    final photo = topic.photos.isEmpty ? null : topic.photos.first;
    return ShareContent(
      target: ShareTarget.forumTopic,
      id: topic.id,
      text: strings.shareTopicText(topic.title),
      title: topic.title,
      photoUrl: _nonEmpty(photo?.photoUrl),
      thumbUrl: _nonEmpty(topic.thumbUrl) ??
          _nonEmpty(photo?.thumbUrl) ??
          _nonEmpty(photo?.photoUrl),
    );
  }

  final ShareTarget target;
  final String id;

  /// «Пропал(а) Барсик. Помогите найти:», sent before the link.
  final String text;

  /// The name or topic title alone.
  final String title;
  final String? photoUrl;
  final String? thumbUrl;
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Opens the system share sheet with [text]; throws when there is none (a browser without
/// `navigator.share`). Replaced in tests.
typedef SystemShare = Future<void> Function(String text, Rect? origin);

final systemShareProvider =
    Provider<SystemShare>((ref) => (text, origin) async {
          await SharePlus.instance.share(ShareParams(
            text: text,
            sharePositionOrigin: origin,
            // Without a share sheet, copy the link instead of opening an email.
            mailToFallbackEnabled: false,
            downloadFallbackEnabled: false,
          ));
        });

/// Opens a Telegram or WhatsApp share address outside the app; false (or a throw) when it
/// could not. Replaced in tests.
typedef ShareLauncher = Future<bool> Function(Uri uri);

final shareLauncherProvider = Provider<ShareLauncher>(
  (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// The public link of a page, marked so the visit can be counted as coming from a share.
Uri shareLink(AppEnvironment environment, ShareTarget target, String id) =>
    environment.publicWebUri.replace(
      path: '/${target.path}/${Uri.encodeComponent(id)}',
      queryParameters: {'src': 'share'},
    );

/// The link as people read it: `mushukistan.uz/lost-pets/<id>`.
String shareLinkLabel(Uri link) => '${link.host}${link.path}';

/// Telegram's share address: the link, with [text] as the message.
Uri telegramShareUri(Uri link, String text) => Uri.parse(
      'https://t.me/share/url?url=${Uri.encodeComponent(link.toString())}'
      '&text=${Uri.encodeComponent(_withoutTrailingColon(text))}',
    );

/// WhatsApp's share address: "[text] link" as the message.
Uri whatsAppShareUri(Uri link, String text) => Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent('$text $link')}',
    );

// Telegram shows the text under the link preview, so the colon that leads into the link reads
// oddly there.
String _withoutTrailingColon(String text) =>
    text.trimRight().replaceFirst(RegExp(r':$'), '');

/// The Instagram Story card of [content].
StoryCardData storyCardData(
  ShareContent content,
  AppStrings strings,
  Uri link,
) =>
    StoryCardData(
      headline: content.title,
      caption: switch (content.target) {
        ShareTarget.post => strings.shareStoryPostCaption,
        ShareTarget.lostPet => strings.shareStoryLostCaption,
        ShareTarget.adoptionPost => strings.shareStoryRehomingCaption,
        ShareTarget.forumTopic => strings.shareStoryForumCaption,
      },
      linkLabel: shareLinkLabel(link),
      accent: switch (content.target) {
        ShareTarget.lostPet => AppPalette.lost,
        ShareTarget.adoptionPost => AppPalette.home,
        ShareTarget.post || ShareTarget.forumTopic => AppPalette.accent,
      },
    );

/// The share menu (Instagram Story, Telegram, WhatsApp, Copy link, More…) for [content].
///
/// Events: `share_opened {target}` when it opens, `share_target_selected {target, channel}` on
/// a choice, `content_shared {target, channel}` once the share went out. A messenger or
/// Instagram that cannot be opened, or a browser without a share sheet, copies the link instead.
Future<void> shareContent(
  BuildContext context,
  WidgetRef ref,
  ShareContent content,
) async {
  final environment = ref.read(appEnvironmentProvider);
  final analytics = ref.read(appAnalyticsProvider);
  final strings = ref.read(appStringsProvider);
  final systemShare = ref.read(systemShareProvider);
  final launcher = ref.read(shareLauncherProvider);
  final instagram = ref.read(instagramStoryShareProvider);
  final composeStory = ref.read(storyCardComposerProvider);
  final link = shareLink(environment, content.target, content.id);
  final target = content.target.event;
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;

  final storyAvailable = await instagram.isAvailable();
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  analytics.track('share_opened', {'target': target});
  final channel = await showModalBottomSheet<ShareChannel>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: AppWidths.compact),
    builder: (_) => ShareSheet(
      strings: strings,
      title: content.title,
      linkLabel: shareLinkLabel(link),
      thumbUrl: content.thumbUrl,
      showInstagramStory: storyAvailable,
    ),
  );
  if (channel == null) return;
  analytics.track(
      'share_target_selected', {'target': target, 'channel': channel.event});

  void shared(ShareChannel channel) => analytics
      .track('content_shared', {'target': target, 'channel': channel.event});
  Future<void> copy() => _copyLink(
        link,
        target: target,
        analytics: analytics,
        messenger: messenger,
        strings: strings,
      );
  Future<void> launch(Uri uri) async {
    bool launched;
    try {
      launched = await launcher(uri);
    } catch (_) {
      launched = false;
    }
    launched ? shared(channel) : await copy();
  }

  switch (channel) {
    case ShareChannel.instagramStory:
      bool sent;
      try {
        final png = await composeStory(
          storyCardData(content, strings, link),
          content.photoUrl,
        );
        sent = await instagram.share(png);
      } catch (_) {
        sent = false;
      }
      sent ? shared(channel) : await copy();
    case ShareChannel.telegram:
      await launch(telegramShareUri(link, content.text));
    case ShareChannel.whatsapp:
      await launch(whatsAppShareUri(link, content.text));
    case ShareChannel.copy:
      await copy();
    case ShareChannel.system:
      try {
        await systemShare('${content.text} $link', origin);
        shared(channel);
      } catch (_) {
        await copy();
      }
  }
}

/// Copies the public link and says so.
Future<void> copyContentLink(
  BuildContext context,
  WidgetRef ref, {
  required ShareTarget target,
  required String id,
}) =>
    _copyLink(
      shareLink(ref.read(appEnvironmentProvider), target, id),
      target: target.event,
      analytics: ref.read(appAnalyticsProvider),
      messenger: ScaffoldMessenger.maybeOf(context),
      strings: ref.read(appStringsProvider),
    );

Future<void> _copyLink(
  Uri link, {
  required String target,
  required AppAnalytics analytics,
  required ScaffoldMessengerState? messenger,
  required AppStrings strings,
}) async {
  await Clipboard.setData(ClipboardData(text: link.toString()));
  analytics.track('content_shared', {'target': target, 'channel': 'copy'});
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(strings.linkCopied)));
}

/// The app bar's share icon: opens the share menu.
class ShareContentButton extends ConsumerWidget {
  const ShareContentButton({super.key, required this.content});

  final ShareContent content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Builder(
      builder: (buttonContext) => IconButton(
        key: const ValueKey('share-content'),
        icon: const Icon(Icons.share_outlined),
        tooltip: strings.share,
        onPressed: () => shareContent(buttonContext, ref, content),
      ),
    );
  }
}

/// The one-time banner on a lost-pet or rehoming page the user has just published
/// (PLAN_BATCH3B §6): ask them to share the link. Closing it, or leaving the page, ends it.
class PublishedShareBanner extends ConsumerStatefulWidget {
  const PublishedShareBanner({super.key, required this.content});

  final ShareContent content;

  @override
  ConsumerState<PublishedShareBanner> createState() =>
      _PublishedShareBannerState();
}

class _PublishedShareBannerState extends ConsumerState<PublishedShareBanner> {
  // Read once: the banner belongs to this visit of the page, not to later ones.
  late final bool _show =
      ref.read(justPublishedProvider) == widget.content.id;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    if (_show) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(justPublishedProvider.notifier).state = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_show || _closed) return const SizedBox.shrink();
    final strings = ref.watch(appStringsProvider);
    final colors = Theme.of(context).colorScheme;
    return Card(
      key: const ValueKey('published-share-banner'),
      color: colors.secondaryContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                strings.sharePublishedBanner,
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
            ),
            Builder(
              builder: (buttonContext) => FilledButton.icon(
                key: const ValueKey('published-share-button'),
                style: AppButtonStyles.small(buttonContext),
                icon: const Icon(Icons.share_outlined),
                label: Text(strings.share),
                onPressed: () =>
                    shareContent(buttonContext, ref, widget.content),
              ),
            ),
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _closed = true),
            ),
          ],
        ),
      ),
    );
  }
}
