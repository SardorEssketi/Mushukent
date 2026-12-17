import 'package:flutter/material.dart';

import '../localization/app_strings.dart';
import '../theme/app_design_tokens.dart';
import '../widgets/app_remote_image.dart';

/// How a share went out: the closed `channel` value of the share events.
enum ShareChannel {
  instagramStory('instagram_story'),
  telegram('telegram'),
  whatsapp('whatsapp'),
  copy('copy'),
  system('system');

  const ShareChannel(this.event);

  final String event;
}

/// The share menu: a header with the photo and the name, then Instagram Story (when
/// [showInstagramStory]), Telegram, WhatsApp, Copy link and More…. Pops the chosen channel.
class ShareSheet extends StatelessWidget {
  const ShareSheet({
    super.key,
    required this.strings,
    required this.title,
    required this.linkLabel,
    required this.showInstagramStory,
    this.thumbUrl,
  });

  final AppStrings strings;
  final String title;
  final String linkLabel;
  final String? thumbUrl;
  final bool showInstagramStory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget option(
      ShareChannel channel, {
      required IconData icon,
      required Color color,
      required String label,
    }) {
      return ListTile(
        key: ValueKey('share-sheet:${channel.event}'),
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: color,
          foregroundColor: Colors.white,
          child: Icon(icon, size: 22),
        ),
        title: Text(label),
        onTap: () => Navigator.of(context).pop(channel),
      );
    }

    final thumb = thumbUrl;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  if (thumb != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.photo),
                      child: AppRemoteImage(
                        thumb,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (context, _, __) => SizedBox.square(
                          dimension: 48,
                          child: ColoredBox(color: colors.surfaceContainer),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          linkLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 8),
            if (showInstagramStory)
              option(
                ShareChannel.instagramStory,
                icon: Icons.add_a_photo_outlined,
                color: const Color(0xFFD62976),
                label: strings.shareInstagramStory,
              ),
            option(
              ShareChannel.telegram,
              icon: Icons.telegram,
              color: const Color(0xFF229ED9),
              label: 'Telegram',
            ),
            option(
              ShareChannel.whatsapp,
              icon: Icons.chat_outlined,
              color: const Color(0xFF1DA851),
              label: 'WhatsApp',
            ),
            option(
              ShareChannel.copy,
              icon: Icons.link,
              color: AppPalette.ink2,
              label: strings.copyLink,
            ),
            option(
              ShareChannel.system,
              icon: Icons.more_horiz,
              color: AppPalette.muted,
              label: strings.shareMore,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
