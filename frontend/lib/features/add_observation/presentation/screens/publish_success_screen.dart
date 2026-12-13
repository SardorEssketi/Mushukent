import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../application/add_observation_controller.dart';

class PublishSuccessScreen extends ConsumerWidget {
  const PublishSuccessScreen({super.key, this.post});

  final PostDetail? post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final createdPost = post;
    final state = ref.watch(addObservationControllerProvider);
    final strings = ref.watch(appStringsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(strings.published)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.screen, AppSpacing.xl, AppSpacing.screen, AppSpacing.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Success is the green tone plus the check and the words.
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.of(context).home.tint,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_rounded,
                      size: 36,
                      color: AppColors.of(context).home.onTint,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    strings.observationPublished,
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.observationSentToBackend,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),
                  if (createdPost != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: AppRemoteImage(
                            createdPost.thumbUrl ?? createdPost.photoUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return ColoredBox(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainer,
                                child: Icon(
                                  Icons.image_not_supported_outlined,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  size: 48,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (createdPost.cat.name?.trim().isNotEmpty == true) ...[
                      DetailRow(
                          label: strings.cats,
                          value: createdPost.cat.name!.trim(),
                          last: true),
                      const SizedBox(height: 24),
                    ],
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () {
                        ref
                            .read(addObservationControllerProvider.notifier)
                            .reset();
                        context.go('/feed');
                      },
                      child: Text(strings.viewFeed),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        ref
                            .read(addObservationControllerProvider.notifier)
                            .reset();
                        context.go('/add/entry');
                      },
                      child: Text(strings.addAnother),
                    ),
                  ),
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      state.errorMessage!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.error,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
