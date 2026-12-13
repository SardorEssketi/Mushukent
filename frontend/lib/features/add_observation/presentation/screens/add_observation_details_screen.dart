import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/location/location_failure_dialog.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/media/image_picker_options.dart';
import '../../../../core/media/photo_limit_notice.dart';
import '../../../../core/media/selected_image_pipeline.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/draft_leave_guard.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../../../core/navigation/new_publication.dart';
import '../../application/add_observation_controller.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../leaderboards/presentation/screens/leaderboard_screen.dart';
import '../../../notifications/application/notification_push.dart';
import '../../../profile/presentation/screens/profile_screen.dart';

class AddObservationDetailsScreen extends ConsumerStatefulWidget {
  const AddObservationDetailsScreen({super.key});

  @override
  ConsumerState<AddObservationDetailsScreen> createState() =>
      _AddObservationDetailsScreenState();
}

class _AddObservationDetailsScreenState
    extends ConsumerState<AddObservationDetailsScreen> {
  bool _picking = false;
  bool _locating = false;
  String? _error;

  /// A picker failure, shown under the photo buttons (UX-11).
  String? _photoError;

  /// What Publish found missing. Shown until that part of the draft is filled in (UX-15).
  _Missing? _missing;

  static _Missing? _missingFor(AddObservationState state) {
    if (!state.hasPhoto) return _Missing.photo;
    if (state.kind != 'needs_help') return null;
    if (!state.hasLocation) return _Missing.location;
    if (state.description.trim().isEmpty) return _Missing.helpDetails;
    return null;
  }

  Future<void> _pick(ImageSource source) async {
    final attemptId = ref.read(addObservationControllerProvider).publicationId;
    if (_picking || ref.read(addObservationControllerProvider).locked) {
      return;
    }
    final current = ref.read(addObservationControllerProvider).photos;
    if (current.length >= 5) return;
    setState(() {
      _picking = true;
      _error = null;
      _photoError = null;
    });
    try {
      final picker = ImagePicker();
      final files = source == ImageSource.gallery
          ? await picker.pickMultiImage(
              imageQuality: pickerImageQuality,
              maxWidth: pickerMaxWidth,
              maxHeight: pickerMaxHeight,
              limit: 5 - current.length,
            )
          : <XFile>[
              if (await picker.pickImage(
                source: ImageSource.camera,
                imageQuality: pickerImageQuality,
                maxWidth: pickerMaxWidth,
                maxHeight: pickerMaxHeight,
              )
                  case final XFile file)
                file,
            ];
      if (files.isEmpty) return;
      final prepared = await preparePickedXFilesForUpload(
        files,
        limit: 5 - current.length,
      );
      if (!mounted) return;
      showDroppedPhotosNotice(context,
          picked: files.length, room: 5 - current.length, max: 5);
      if (ref.read(addObservationControllerProvider).publicationId !=
          attemptId) {
        return;
      }
      ref.read(addObservationControllerProvider.notifier).setPhotos([
        ...current,
        for (final photo in prepared)
          ObservationPhotoUpload(
            bytes: photo.bytes,
            filename: photo.filename,
            contentType: photo.contentType,
          ),
      ]);
    } catch (error) {
      logPhotoPipelineFailure('cat_post_picker', error);
      if (mounted) {
        setState(() => _photoError =
            selectedImageErrorMessage(ref.read(appStringsProvider), error));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _useCurrentLocation() async {
    final attemptId = ref.read(addObservationControllerProvider).publicationId;
    if (_locating) return;
    final strings = ref.read(appStringsProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.useCurrentLocationTitle),
        content: Text(strings.useCurrentLocationMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.continueAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final service = ref.read(locationServiceProvider);
      final result = await service.locate();
      if (!mounted) return;
      if (ref.read(addObservationControllerProvider).publicationId !=
          attemptId) {
        return;
      }
      if (ref.read(addObservationControllerProvider).locked) {
        return;
      }
      final location = result.point;
      if (location == null) {
        // QA P5: say why and offer the settings or the map picker.
        setState(() => _locating = false);
        await explainLocationFailure(
          context,
          strings: strings,
          failure: result.failure!,
          service: service,
          onChooseOnMap: () => context.push('/add/location'),
        );
      } else {
        ref
            .read(addObservationControllerProvider.notifier)
            .setLocation(location);
      }
    } catch (_) {
      if (mounted) setState(() => _error = strings.couldNotResolveYourLocation);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addObservationControllerProvider);
    final controller = ref.read(addObservationControllerProvider.notifier);
    final strings = ref.watch(appStringsProvider);
    final needsHelp = state.kind == 'needs_help';
    // UX-15: once the missing part is filled in, its message goes (the next one, if any, is
    // shown on the next Publish).
    ref.listen<AddObservationState>(addObservationControllerProvider,
        (previous, next) {
      final missing = _missing;
      if (missing != null && _missingFor(next) != missing) {
        setState(() => _missing = null);
      }
      // A location that could not be found is no longer a problem once one is chosen.
      if (_error != null &&
          next.hasLocation &&
          previous?.location != next.location) {
        setState(() => _error = null);
      }
    });
    final missingMessage = switch (_missing) {
      _Missing.photo => strings.addAtLeastOnePhoto,
      _Missing.location => strings.needsHelpLocationRequired,
      _Missing.helpDetails => strings.helpDetailsRequired,
      null => null,
    };
    final formError = _error ?? missingMessage ?? state.errorMessage;

    return DraftLeaveGuard(
      // QA P4: Back with content asks whether to keep the draft.
      hasDraft: state.hasDraft && !state.locked,
      onDiscard: () =>
          ref.read(addObservationControllerProvider.notifier).reset(),
      keptMessage: strings.draftKeptInCreate,
      child: Scaffold(
        appBar: AppBar(
            title:
                Text(needsHelp ? strings.needsHelp : strings.catObservation)),
        body: AppContentWidth(
          maxWidth: AppWidths.readable,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.screen,
                AppSpacing.lg, AppSpacing.screen, AppSpacing.xl),
            children: [
              Align(
                  alignment: Alignment.centerLeft,
                  child: needsHelp
                      ? StatusBadge(
                          label: strings.needsHelp,
                          status: AppStatus.help,
                          icon: Icons.favorite_outline_rounded,
                        )
                      : AppBadge(
                          label: strings.catObservation,
                          icon: Icons.photo_camera_outlined,
                          color: Theme.of(context).colorScheme.onSurface,
                        )),
              const SizedBox(height: AppSpacing.md),
              Text(
                needsHelp ? strings.helpThisCat : strings.shareCatPost,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                needsHelp
                    ? strings.helpThisCatSubtitle
                    : strings.shareCatPostSubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FormSection(
                title: strings.photos,
                trailing: Text('${state.photos.length}/5',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        )),
                children: [
                  if (state.photos.isNotEmpty) ...[
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (var index = 0; index < state.photos.length; index++)
                        Stack(children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadii.photo),
                            child: Image.memory(state.photos[index].bytes,
                                width: 96, height: 96, fit: BoxFit.cover),
                          ),
                          Positioned(
                            right: 0,
                            top: 0,
                            child: PhotoRemoveButton(
                              position: index + 1,
                              total: state.photos.length,
                              strings: strings,
                              onPressed: _picking || state.locked
                                  ? null
                                  : () {
                                      final photos = [...state.photos]
                                        ..removeAt(index);
                                      controller.setPhotos(photos);
                                    },
                            ),
                          ),
                        ]),
                    ]),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  AppActionGroup(children: [
                    FilledButton.tonalIcon(
                      onPressed:
                          _picking || state.locked || state.photos.length >= 5
                              ? null
                              : () => unawaited(_pick(ImageSource.gallery)),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(strings.chooseFromGallery),
                    ),
                    FilledButton.tonalIcon(
                      onPressed:
                          _picking || state.locked || state.photos.length >= 5
                              ? null
                              : () => unawaited(_pick(ImageSource.camera)),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(strings.takeAPhoto),
                    ),
                  ]),
                  if (_picking) ...[
                    const SizedBox(height: AppSpacing.sm),
                    const LinearProgressIndicator(),
                    const SizedBox(height: AppSpacing.xs),
                    Text(strings.preparingPhotoForUpload,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                  if (_photoError != null) PhotoPickerErrorText(_photoError!),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                key: ValueKey('${state.publicationId}:name'),
                enabled: !state.locked,
                initialValue: state.catName,
                decoration: InputDecoration(
                  labelText: strings.catNameOptionalLabel,
                ),
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                onChanged: controller.setCatName,
              ),
              const SizedBox(height: AppSpacing.md),
              FormSection(
                title: needsHelp ? strings.location : strings.locationOptional,
                helper: state.location == null
                    ? (needsHelp
                        ? strings.needsHelpLocationHelp
                        : strings.optionalCatPostLocationHelp)
                    : null,
                children: [
                  if (state.location != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.location_on_outlined),
                      title: Text(strings.locationSelected),
                      subtitle: Text(strings.placeName(
                          state.location!.latitude, state.location!.longitude)),
                      trailing: needsHelp
                          ? null
                          : IconButton(
                              tooltip: strings.removeLocation,
                              onPressed: state.locked
                                  ? null
                                  : controller.clearLocation,
                              icon: const Icon(Icons.close),
                            ),
                    ),
                  AppActionGroup(children: [
                    OutlinedButton.icon(
                      onPressed: _locating || state.locked
                          ? null
                          : _useCurrentLocation,
                      icon: _locating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.my_location_outlined),
                      label: Text(strings.updateLocationFromDevice),
                    ),
                    OutlinedButton.icon(
                      onPressed: state.locked
                          ? null
                          : () => context.push('/add/location'),
                      icon: const Icon(Icons.map_outlined),
                      label: Text(strings.chooseOnMap),
                    ),
                  ]),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                key: ValueKey('${state.publicationId}:description'),
                enabled: !state.locked,
                initialValue: state.description,
                decoration: InputDecoration(
                  labelText: needsHelp
                      ? strings.helpDetailsLabel
                      : strings.addNoteOptional,
                ),
                maxLength: 2000,
                maxLines: 4,
                onChanged: controller.setDescription,
              ),
              if (formError != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  formError,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: state.submitting ||
                        state.completedUnavailable ||
                        _picking ||
                        _locating
                    ? null
                    : () async {
                        final issue = _missingFor(state);
                        if (issue != null) {
                          setState(() {
                            _missing = issue;
                            _error = null;
                          });
                          return;
                        }
                        setState(() {
                          _error = null;
                          _missing = null;
                        });
                        // Read before the await: the screen may be gone when publishing
                        // ends (APP-01).
                        final container =
                            ProviderScope.containerOf(context, listen: false);
                        final router = GoRouter.maybeOf(context);
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          final post = await controller.submit(
                            strings: strings,
                          );
                          container.invalidate(feedPostsProvider);
                          container
                              .read(postMutationRevisionProvider.notifier)
                              .state++;
                          container.invalidate(profileMeProvider);
                          container.invalidate(leaderboardProvider);
                          container
                              .read(pushPromptRequestProvider.notifier)
                              .state = PushPromptContext.post;
                          controller.reset();
                          // E2E-07: open the new post over the Feed.
                          openNewPublication(
                              container, router, '/posts/${post.id}');
                          messenger
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(
                              content: Text(needsHelp
                                  ? strings.helpRequestPublished
                                  : strings.postPublished),
                            ));
                        } catch (_) {
                          // Error is surfaced by controller state.
                        }
                      },
                child: state.submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        state.completedUnavailable
                            ? strings.publicationAlreadyPublished
                            : state.outcomeUnknown
                                ? strings.checkPublicationStatus
                                : needsHelp
                                    ? strings.publishNeedsHelp
                                    : strings.publishObservation,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Missing { photo, location, helpDetails }
