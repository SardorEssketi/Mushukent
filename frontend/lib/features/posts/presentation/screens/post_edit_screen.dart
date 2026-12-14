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
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_field_counter.dart';
import '../../../../core/widgets/app_photo_picker.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../add_observation/presentation/screens/add_observation_location_screen.dart';
import '../../../feed/presentation/screens/feed_screen.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../profile/presentation/screens/user_activity_screen.dart';
import 'post_detail_screen.dart';

class PostEditScreen extends ConsumerStatefulWidget {
  const PostEditScreen({super.key, required this.postId});

  final String postId;

  @override
  ConsumerState<PostEditScreen> createState() => _PostEditScreenState();
}

class _PostEditScreenState extends ConsumerState<PostEditScreen> {
  final _descriptionController = TextEditingController();
  bool _initialized = false;
  bool _saving = false;
  bool _pickingPhotos = false;
  bool _isPublic = true;
  GeoPoint? _location;
  String _kind = 'observation';
  List<ObservationPhotoUpload>? _replacementPhotos;

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  void _initialize(PostDetail post) {
    if (_initialized) {
      return;
    }
    _initialized = true;
    _descriptionController.text = post.description ?? '';
    _isPublic = post.isPublic;
    _location = post.location;
    _kind = post.kind;
  }

  Future<void> _replacePhotos(AppStrings strings) async {
    if (_pickingPhotos) {
      return;
    }
    late final List<XFile> images;
    try {
      images = await ImagePicker().pickMultiImage(
        imageQuality: pickerImageQuality,
        maxWidth: pickerMaxWidth,
        maxHeight: pickerMaxHeight,
        limit: 5,
      );
    } catch (error) {
      logPhotoPipelineFailure('post_edit_gallery_picker', error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(selectedImageErrorMessage(strings, error))),
        );
      }
      return;
    }
    if (images.isEmpty) {
      return;
    }
    if (!mounted) {
      releasePickedXFiles(images);
      return;
    }
    setState(() => _pickingPhotos = true);
    try {
      final preparedPhotos = await preparePickedXFilesForUpload(images);
      final uploads = preparedPhotos
          .map(
            (prepared) => ObservationPhotoUpload(
              bytes: prepared.bytes,
              filename: prepared.filename,
              contentType: prepared.contentType,
            ),
          )
          .toList(growable: false);
      if (mounted) {
        showDroppedPhotosNotice(context,
            picked: images.length, room: 5, max: 5);
        setState(() => _replacementPhotos = uploads);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(selectedImageErrorMessage(strings, error))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _pickingPhotos = false);
      }
    }
  }

  Future<void> _useCurrentLocation(AppStrings strings) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.useCurrentLocationTitle),
        content: Text(strings.useCurrentLocationMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.continueAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final result = await LocationService().locate();
    if (!mounted) {
      return;
    }
    final location = result.point;
    if (location == null) {
      await explainLocationFailure(
        context,
        strings: strings,
        failure: result.failure!,
      );
      return;
    }
    setState(() => _location = location);
  }

  Future<void> _chooseOnMap() async {
    final picked = await pickLocationOnMap(
      context,
      initial: _location,
      needsHelp: _kind == 'needs_help',
    );
    if (picked == null || !mounted) return;
    setState(() => _location = picked);
  }

  Future<void> _save(AppStrings strings) async {
    if (_saving) {
      return;
    }
    if (_kind == 'needs_help' && _location == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.needsHelpLocationRequired)),
      );
      return;
    }
    if (_kind == 'needs_help' && _descriptionController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.helpDetailsRequired)),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(mushukistanApiProvider).updateObservation(
            postId: widget.postId,
            description: _descriptionController.text,
            location: _location,
            isPublic: _isPublic,
            kind: _kind,
            replacementPhotos: _replacementPhotos,
          );
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(postDetailProvider(widget.postId));
      ref.invalidate(feedPostsProvider);
      ref.invalidate(profileMeProvider);
      ref.invalidate(userPostsProvider);
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        // Opened by address there is no page to return to: show the
        // publication instead.
        if (context.canPop()) {
          context.pop(true);
        } else {
          context.go('/posts/${widget.postId}');
        }
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(strings.changesSaved)));
      }
    } on MushukistanApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(photoUploadErrorMessage(strings, error))),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.couldNotSaveChanges)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final postAsync = ref.watch(postDetailProvider(widget.postId));
    return Scaffold(
      appBar: AppBar(
        // Opened by its address, Back leads to the post.
        leading: AppBackButton(fallbackLocation: '/posts/${widget.postId}'),
        title: Text(strings.editObservation),
      ),
      body: postAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => AppStatePanel(
          icon: Icons.error_outline,
          title: strings.editObservation,
          message: strings.couldNotLoadSection,
          action: FilledButton(
            onPressed: () => ref.invalidate(postDetailProvider(widget.postId)),
            child: Text(strings.retry),
          ),
        ),
        data: (post) {
          _initialize(post);
          final replacement = _replacementPhotos;
          return AppContentWidth(
            maxWidth: AppWidths.readable,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                FormSection(
                  title: strings.photos,
                  children: [
                    // The tile replaces the whole set, so it stays at five photos too.
                    AppPhotoPicker(
                      thumbnails: [
                        if (replacement != null)
                          for (final photo in replacement)
                            Image.memory(photo.bytes, fit: BoxFit.cover)
                        else
                          for (final url in post.photoUrls)
                            AppRemoteImage(
                              url,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Center(
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                      ],
                      limit: 5,
                      addLabel: strings.replacePhotos,
                      addCaption: strings.replacePhotosShort,
                      addIcon: Icons.photo_library_outlined,
                      addTileKey: const ValueKey('post-edit-replace-photos'),
                      keepAddTileWhenFull: true,
                      onPickGallery: () => unawaited(_replacePhotos(strings)),
                      enabled: !_saving,
                      busy: _pickingPhotos,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: _descriptionController,
                  maxLength: 2000,
                  buildCounter: appFieldCounter,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: _kind == 'needs_help'
                        ? strings.helpDetailsLabel
                        : strings.addNoteOptional,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isPublic,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _isPublic = value),
                  title: Text(strings.privacy),
                  subtitle: Text(_isPublic
                      ? strings.postVisibleToEveryone
                      : strings.postVisibleOnlyToYou),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  initialValue: _kind,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: strings.post),
                  items: [
                    DropdownMenuItem(
                      value: 'observation',
                      child: Text(strings.catObservation),
                    ),
                    DropdownMenuItem(
                      value: 'needs_help',
                      child: Text(strings.needsHelp),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _kind = value ?? _kind),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.my_location_outlined),
                  title: Text(strings.updateLocationFromDevice),
                  subtitle: Text(_location == null
                      ? (_kind == 'needs_help'
                          ? strings.needsHelpLocationHelp
                          : strings.optionalCatPostLocationHelp)
                      : strings.placeName(
                          _location!.latitude, _location!.longitude)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _saving ? null : () => _useCurrentLocation(strings),
                ),
                // UX-12: the point can be moved on the map, like in the new-post form.
                ListTile(
                  key: const ValueKey('post-edit-choose-on-map'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.map_outlined),
                  title: Text(strings.chooseOnMap),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _saving ? null : _chooseOnMap,
                ),
                if (_location != null && _kind != 'needs_help')
                  TextButton.icon(
                    onPressed:
                        _saving ? null : () => setState(() => _location = null),
                    icon: const Icon(Icons.location_off_outlined),
                    label: Text(strings.removeLocation),
                  ),
                const SizedBox(height: AppSpacing.xl),
                FilledButton(
                  onPressed: _saving ? null : () => _save(strings),
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(strings.saveChanges),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
