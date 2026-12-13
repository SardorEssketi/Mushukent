import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/location/location_failure_dialog.dart';
import '../../../../core/location/location_service.dart';
import '../../../../core/media/image_picker_options.dart';
import '../../../../core/media/photo_limit_notice.dart';
import '../../../../core/media/selected_image_pipeline.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/storage/token_store.dart';
import '../../../../core/storage/token_store_provider.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../notifications/application/notification_push.dart';
import '../../../../core/widgets/draft_leave_guard.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../../../core/widgets/osm_attribution.dart';
import '../../../../core/navigation/new_publication.dart';
import '../../../add_observation/application/pet_post_draft_controller.dart';
import '../../../add_observation/presentation/widgets/contact_share_notice.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../map/application/map_tiles.dart';

class LostPetCreateScreen extends ConsumerStatefulWidget {
  const LostPetCreateScreen({super.key});

  @override
  ConsumerState<LostPetCreateScreen> createState() =>
      _LostPetCreateScreenState();
}

class _LostPetCreateScreenState extends ConsumerState<LostPetCreateScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isPickingPhotos = false;
  String? _error;

  /// A picker failure, shown under the photos (UX-11).
  String? _photoError;
  StreamSubscription<void>? _sessionChanges;

  PetPostDraftController get _draft => ref.read(lostPetDraftProvider.notifier);

  @override
  void initState() {
    super.initState();
    final store = ref.read(tokenStoreProvider);
    if (store is GuardedAuthTokenStore) {
      // The draft provider clears the draft itself on a session change.
      _sessionChanges = store.sessionChanges.listen((_) {
        if (!mounted) return;
        setState(() {
          _isPickingPhotos = false;
          _error = null;
        });
      });
    }
  }

  @override
  void dispose() {
    _sessionChanges?.cancel();
    super.dispose();
  }

  Future<void> _pickPhotos() async {
    final draft = ref.read(lostPetDraftProvider);
    final attemptId = draft.publicationId;
    if (_isPickingPhotos || draft.locked) {
      return;
    }
    final strings = ref.read(appStringsProvider);
    setState(() {
      _isPickingPhotos = true;
      _error = null;
      _photoError = null;
    });
    try {
      final files = await ImagePicker().pickMultiImage(
        imageQuality: pickerImageQuality,
        maxWidth: pickerMaxWidth,
        maxHeight: pickerMaxHeight,
        limit: 5 - draft.photos.length,
      );
      if (files.isEmpty) {
        return;
      }
      final preparedPhotos = await preparePickedXFilesForUpload(
        files,
        limit: 5 - draft.photos.length,
      );
      if (mounted) {
        showDroppedPhotosNotice(context,
            picked: files.length, room: 5 - draft.photos.length, max: 5);
      }
      final uploads = preparedPhotos
          .map(
            (prepared) => LostPetPhotoUpload(
              bytes: prepared.bytes,
              filename: prepared.filename,
              contentType: prepared.contentType,
            ),
          )
          .toList(growable: false);
      if (mounted &&
          ref.read(lostPetDraftProvider).publicationId == attemptId) {
        _draft.addPhotos(uploads);
      }
    } catch (error) {
      logPhotoPipelineFailure('lost_pet_gallery_picker', error);
      if (mounted) {
        setState(() => _photoError = selectedImageErrorMessage(strings, error));
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingPhotos = false);
      }
    }
  }

  Future<void> _submit() async {
    final strings = ref.read(appStringsProvider);
    final draft = ref.read(lostPetDraftProvider);
    if (draft.submitting || _isPickingPhotos || draft.completedUnavailable) {
      return;
    }
    if (draft.photos.isEmpty) {
      setState(() {
        _error = strings.addAtLeastOnePhoto;
      });
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    if (draft.location == null) {
      setState(() {
        _error = strings.pointLastSeenLocation;
      });
      return;
    }
    setState(() => _error = null);
    // Read before the await: the screen may be gone when publishing ends (APP-01).
    final draftController = _draft;
    final container = ProviderScope.containerOf(context, listen: false);
    final router = GoRouter.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final id = await draftController.submit(strings: strings);
    if (id == null) return;
    container.invalidate(feedPostsProvider);
    // "My posts" lists refresh like after any other publication.
    container.read(postMutationRevisionProvider.notifier).state++;
    draftController.reset();
    // Nearby alerts and push are offered once the listing is out, not before the owner can
    // start it (QA P6): one dialog at a time, over whatever page is visible then.
    container.read(pushPromptRequestProvider.notifier).state =
        PushPromptContext.lostPet;
    // E2E-07: open the new listing over the Feed, with the one-time share banner.
    openNewPublication(container, router, '/lost-pets/$id', bannerFor: id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(strings.listingPublished)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final draft = ref.watch(lostPetDraftProvider);
    final photos = draft.photos;
    final draftLocked = draft.locked;
    final error = _error ?? draft.errorMessage;

    return DraftLeaveGuard(
      // QA P4: Back with content asks whether to keep the draft.
      hasDraft: draft.hasDraft && !draftLocked,
      onDiscard: () => ref.read(lostPetDraftProvider.notifier).reset(),
      keptMessage: strings.draftKeptInCreate,
      child: Scaffold(
        appBar: AppBar(title: Text(strings.lostPet)),
        body: AppContentWidth(
          maxWidth: AppWidths.readable,
          child: Form(
            key: _formKey,
            // UX-15: an error goes away as soon as its field is fixed.
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.screen),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: StatusBadge(
                    label: strings.lostPet,
                    status: AppStatus.lost,
                    solid: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  strings.createLostPetAlert,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  strings.createLostPetAlertHelp,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: AppSpacing.xl),
                FormSection(
                  title: strings.photos,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var index = 0; index < photos.length; index++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(AppRadii.photo),
                                child: Image.memory(
                                  photos[index].bytes,
                                  width: 92,
                                  height: 92,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: PhotoRemoveButton(
                                  position: index + 1,
                                  total: photos.length,
                                  strings: strings,
                                  onPressed: draftLocked
                                      ? null
                                      : () => _draft.removePhotoAt(index),
                                ),
                              ),
                            ],
                          ),
                        OutlinedButton.icon(
                          onPressed:
                              draftLocked || _isPickingPhotos || photos.length >= 5
                                  ? null
                                  : _pickPhotos,
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: Text('${strings.addPhotos} (${photos.length}/5)'),
                        ),
                      ],
                    ),
                    if (_photoError != null)
                      PhotoPickerErrorText(_photoError!),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: ValueKey('${draft.publicationId}:petName'),
                  enabled: !draftLocked,
                  initialValue: draft.petName,
                  onChanged: _draft.setPetName,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: strings.petsName,
                    hintText: strings.petNameHint,
                  ),
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    if (name.isEmpty) {
                      return strings.enterPetsName;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                FormSection(
                  title: strings.lastSeen,
                  children: [
                    IgnorePointer(
                      ignoring: draftLocked,
                      child: LostPetLocationPicker(
                        key: ValueKey(draft.publicationId),
                        strings: strings,
                        selectedLocation: draft.location,
                        onSelected: (location) {
                          if (ref.read(lostPetDraftProvider).locked) return;
                          setState(() => _error = null);
                          _draft.setLocation(location);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: ValueKey('${draft.publicationId}:info'),
                  enabled: !draftLocked,
                  initialValue: draft.additionalInfo,
                  onChanged: _draft.setAdditionalInfo,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    labelText: strings.additionalInformation,
                    alignLabelWithHint: true,
                  ),
                ),
                // The profile phone is the consent: name what will be shared.
                const ContactShareNotice(),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: draft.submitting ||
                          _isPickingPhotos ||
                          draft.completedUnavailable
                      ? null
                      : () => unawaited(_submit()),
                  icon: draft.submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.publish_outlined),
                  label: Text(draft.completedUnavailable
                      ? strings.publicationAlreadyPublished
                      : draft.outcomeUnknown
                          ? strings.checkPublicationStatus
                          : strings.publishLostPet),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LostPetLocationPicker extends StatefulWidget {
  const LostPetLocationPicker({
    super.key,
    required this.strings,
    required this.selectedLocation,
    required this.onSelected,
  });

  final AppStrings strings;
  final GeoPoint? selectedLocation;
  final ValueChanged<GeoPoint> onSelected;

  @override
  State<LostPetLocationPicker> createState() => _LostPetLocationPickerState();
}

class _LostPetLocationPickerState extends State<LostPetLocationPicker> {
  static const _initialCenter = LatLng(41.3111, 69.2797);
  final MapController _mapController = MapController();
  late final TileLayer _tileLayer = buildMapTileLayer();
  bool _locating = false;

  Future<void> _useCurrentLocation() async {
    if (_locating) {
      return;
    }
    setState(() {
      _locating = true;
    });
    try {
      final result = await LocationService().locate();
      final location = result.point;
      if (location == null) {
        // QA P5: the reason and, where it helps, the settings; the map is right here.
        if (mounted) {
          await explainLocationFailure(
            context,
            strings: widget.strings,
            failure: result.failure!,
          );
        }
        return;
      }
      widget.onSelected(location);
      _mapController.move(
        LatLng(location.latitude, location.longitude),
        16,
      );
    } finally {
      if (mounted) {
        setState(() {
          _locating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selected = widget.selectedLocation;
    final selectedPoint =
        selected == null ? null : LatLng(selected.latitude, selected.longitude);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.card),
          child: SizedBox(
            height: 320,
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: selectedPoint ?? _initialCenter,
                initialZoom: 13.5,
                cameraConstraint: CameraConstraint.contain(
                  bounds: mapPickerBounds,
                ),
                minZoom: 11,
                maxZoom: 18,
                // Inside a scrolling form one finger must scroll the page (QA P8): on touch
                // screens the map moves and zooms with two fingers; the mouse wheel scrolls.
                interactionOptions: const InteractionOptions(
                  flags: kIsWeb
                      ? InteractiveFlag.drag |
                          InteractiveFlag.pinchZoom |
                          InteractiveFlag.doubleTapZoom
                      : InteractiveFlag.pinchMove |
                          InteractiveFlag.pinchZoom |
                          InteractiveFlag.doubleTapZoom,
                ),
                onTap: (_, point) {
                  widget.onSelected(
                    GeoPoint(
                      latitude: point.latitude,
                      longitude: point.longitude,
                    ),
                  );
                },
              ),
              children: [
                _tileLayer,
                if (selectedPoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: selectedPoint,
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.location_on,
                          color: AppColors.of(context).lost.solid,
                          size: 40,
                        ),
                      ),
                    ],
                  ),
                const OsmAttribution(compact: true),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(Icons.touch_app_outlined,
                size: 18, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selected == null
                    ? widget.strings.tapMapForLastSeen
                    : widget.strings.lastSeenLocationSelected,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          ],
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(Icons.pan_tool_outlined,
                  size: 18, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.strings.twoFingersMoveMap,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _locating ? null : _useCurrentLocation,
                icon: _locating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_outlined),
                label: Text(widget.strings.centerOnUser),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
