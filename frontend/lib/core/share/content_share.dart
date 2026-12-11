import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../analytics/app_analytics.dart';
import '../config/app_environment.dart';
import '../localization/app_strings.dart';

/// What can be shared (PLAN_BATCH3B 0.3). [event] is the closed `target` value of the
/// `content_shared` event; [path] the public web path of the page.
enum ShareTarget {
  post('post', 'posts'),
  lostPet('lost_pet', 'lost-pets'),
  adoptionPost('adoption_post', 'adoption-posts'),
  forumTopic('forum_topic', 'forum/topics');

  const ShareTarget(this.event, this.path);

  final String event;
  final String path;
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

/// The public link of a page, marked so the visit can be counted as coming from a share.
Uri shareLink(AppEnvironment environment, ShareTarget target, String id) =>
    environment.publicWebUri.replace(
      path: '/${target.path}/${Uri.encodeComponent(id)}',
      queryParameters: {'src': 'share'},
    );

/// Shares "[text] link" through the system sheet, or copies the link when there is no sheet.
/// [text] names the content only (title, pet or cat name), never a contact.
Future<void> shareContent(
  BuildContext context,
  WidgetRef ref, {
  required ShareTarget target,
  required String id,
  required String text,
}) async {
  final link = shareLink(ref.read(appEnvironmentProvider), target, id);
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  try {
    await ref.read(systemShareProvider)('$text $link', origin);
    ref
        .read(appAnalyticsProvider)
        .track('content_shared', {'target': target.event, 'channel': 'system'});
  } catch (_) {
    if (context.mounted) {
      await copyContentLink(context, ref, target: target, id: id);
    }
  }
}

/// Copies the public link and says so.
Future<void> copyContentLink(
  BuildContext context,
  WidgetRef ref, {
  required ShareTarget target,
  required String id,
}) async {
  final link = shareLink(ref.read(appEnvironmentProvider), target, id);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final strings = ref.read(appStringsProvider);
  await Clipboard.setData(ClipboardData(text: link.toString()));
  ref
      .read(appAnalyticsProvider)
      .track('content_shared', {'target': target.event, 'channel': 'copy'});
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(strings.linkCopied)));
}

/// The app bar's share icon.
class ShareContentButton extends ConsumerWidget {
  const ShareContentButton({
    super.key,
    required this.target,
    required this.id,
    required this.text,
  });

  final ShareTarget target;
  final String id;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    return Builder(
      builder: (buttonContext) => IconButton(
        key: const ValueKey('share-content'),
        icon: const Icon(Icons.share_outlined),
        tooltip: strings.share,
        onPressed: () => shareContent(buttonContext, ref,
            target: target, id: id, text: text),
      ),
    );
  }
}
