import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/media/image_picker_options.dart';
import '../../../../core/media/photo_limit_notice.dart';
import '../../../../core/media/selected_image_pipeline.dart';
import '../../../../core/network/api_error.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/draft_leave_guard.dart';
import '../../../../core/widgets/form_icon_buttons.dart';
import '../../../../core/widgets/publication_unavailable.dart';
import '../../../notifications/application/notification_push.dart';
import '../../application/forum_providers.dart';
import '../../application/forum_topic_draft_controller.dart';
import '../forum_strings.dart';
import 'forum_screen.dart' show forumClockProvider;

/// Picks images for a new topic; overridden in tests.
/// [picked] is how many the picker returned, so the form can say when some did not fit (QA P12).
typedef ForumPhotoPicker
    = Future<({List<LostPetPhotoUpload> photos, int picked})> Function(
        int limit);

final forumPhotoPickerProvider = Provider<ForumPhotoPicker>((ref) {
  return (limit) async {
    final files = await ImagePicker().pickMultiImage(
      imageQuality: pickerImageQuality,
      maxWidth: pickerMaxWidth,
      maxHeight: pickerMaxHeight,
      limit: limit,
    );
    if (files.isEmpty) return (photos: const <LostPetPhotoUpload>[], picked: 0);
    final prepared = await preparePickedXFilesForUpload(files, limit: limit);
    return (
      photos: prepared
          .map((item) => LostPetPhotoUpload(
                bytes: item.bytes,
                filename: item.filename,
                contentType: item.contentType,
              ))
          .toList(growable: false),
      picked: files.length,
    );
  };
});

String? validateForumTitle(ForumStrings strings, String? value) =>
    (value?.trim() ?? '').isEmpty
        ? strings.get('title_required')
        : _tooLong(strings, value!, forumTitleMaxLength);

String? validateForumBody(ForumStrings strings, String? value) =>
    (value?.trim() ?? '').isEmpty
        ? strings.get('body_required')
        : _tooLong(strings, value!, forumBodyMaxLength);

/// QA P12 / E2E-22: a pasted text over the limit is kept and the field says how much to cut,
/// instead of the end being dropped without a word.
String? _tooLong(ForumStrings strings, String value, int max) {
  final count = value.characters.length;
  if (count <= max) return null;
  return strings
      .get('too_long')
      .replaceAll('{count}', '$count')
      .replaceAll('{max}', '$max');
}

/// New topic: category, title, text and up to three photos. Uses the in-memory
/// draft and publication id like the other create flows.
class ForumTopicCreateScreen extends ConsumerStatefulWidget {
  const ForumTopicCreateScreen({super.key});

  @override
  ConsumerState<ForumTopicCreateScreen> createState() =>
      _ForumTopicCreateScreenState();
}

class _ForumTopicCreateScreenState
    extends ConsumerState<ForumTopicCreateScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _picking = false;
  String? _error;

  ForumTopicDraftController get _draft =>
      ref.read(forumTopicDraftProvider.notifier);

  Future<void> _pickPhotos() async {
    final draft = ref.read(forumTopicDraftProvider);
    if (_picking || draft.locked) return;
    final attemptId = draft.publicationId;
    final appStrings = ref.read(appStringsProvider);
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final room = forumTopicMaxPhotos - draft.photos.length;
      final (:photos, :picked) = await ref.read(forumPhotoPickerProvider)(room);
      if (mounted) {
        showDroppedPhotosNotice(context,
            picked: picked, room: room, max: forumTopicMaxPhotos);
      }
      if (photos.isNotEmpty &&
          mounted &&
          ref.read(forumTopicDraftProvider).publicationId == attemptId) {
        _draft.addPhotos(photos);
      }
    } catch (error) {
      logPhotoPipelineFailure('forum_gallery_picker', error);
      if (mounted) {
        setState(() => _error = selectedImageErrorMessage(appStrings, error));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    final strings = ref.read(forumStringsProvider);
    final appStrings = ref.read(appStringsProvider);
    final draft = ref.read(forumTopicDraftProvider);
    final clock = ref.read(forumClockProvider);
    if (draft.submitting || _picking || draft.completedUnavailable) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _error = null);
    // Read before the await: the screen may be gone when publishing ends (APP-01). The topic is
    // then published anyway; the draft is cleared and the lists refreshed.
    final draftController = _draft;
    final container = ProviderScope.containerOf(context, listen: false);
    final created = await draftController.submit(
      describeError: (MushukistanApiException error) => forumPublicationError(
        strings,
        (error) => publicationErrorMessage(appStrings, error),
        error,
        now: clock,
      ),
      fallbackError: strings.get('save_failed'),
    );
    if (created == null) return;
    draftController.reset();
    container.read(postMutationRevisionProvider.notifier).state++;
    container.read(pushPromptRequestProvider.notifier).state =
        PushPromptContext.forumTopic;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    context.pushReplacement('/forum/topics/${created.id}');
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(strings.get('published'))));
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(forumStringsProvider);
    final appStrings = ref.watch(appStringsProvider);
    final draft = ref.watch(forumTopicDraftProvider);
    final locked = draft.locked;
    final error = _error ?? draft.errorMessage;
    return DraftLeaveGuard(
      // QA P4: Back with content asks whether to keep the draft.
      hasDraft: draft.hasDraft && !locked,
      onDiscard: () => ref.read(forumTopicDraftProvider.notifier).reset(),
      keptMessage: strings.get('draft_kept'),
      child: Scaffold(
        appBar: AppBar(title: Text(strings.get('new_topic'))),
        body: AppContentWidth(
          maxWidth: AppWidths.readable,
          child: Form(
            key: _formKey,
            // UX-15: an error goes away as soon as its field is fixed.
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            child: ListView(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screen, vertical: AppSpacing.lg),
              children: [
                ForumCategoryField(
                  key: ValueKey('${draft.publicationId}:category'),
                  strings: strings,
                  value: draft.category,
                  enabled: !locked,
                  onChanged: _draft.setCategory,
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  key: ValueKey('${draft.publicationId}:title'),
                  enabled: !locked,
                  initialValue: draft.title,
                  onChanged: _draft.setTitle,
                  maxLength: forumTitleMaxLength,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: strings.get('topic_title'),
                    hintText: strings.get('topic_title_hint'),
                  ),
                  validator: (value) => validateForumTitle(strings, value),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: ValueKey('${draft.publicationId}:body'),
                  enabled: !locked,
                  initialValue: draft.body,
                  onChanged: _draft.setBody,
                  minLines: 5,
                  maxLines: 12,
                  maxLength: forumBodyMaxLength,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: strings.get('topic_body'),
                    hintText: strings.get('topic_body_hint'),
                    alignLabelWithHint: true,
                  ),
                  validator: (value) => validateForumBody(strings, value),
                ),
                const SizedBox(height: AppSpacing.lg),
                FormSection(
                  title: strings.get('photos'),
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (var index = 0;
                            index < draft.photos.length;
                            index++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(AppRadii.photo),
                                child: Image.memory(
                                  draft.photos[index].bytes,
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
                                  total: draft.photos.length,
                                  strings: appStrings,
                                  onPressed: locked
                                      ? null
                                      : () => _draft.removePhotoAt(index),
                                ),
                              ),
                            ],
                          ),
                        if (draft.photos.length < forumTopicMaxPhotos)
                          FilledButton.tonalIcon(
                            onPressed: locked || _picking
                                ? null
                                : () => unawaited(_pickPhotos()),
                            style: AppButtonStyles.small(context),
                            icon:
                                const Icon(Icons.add_photo_alternate_outlined),
                            label: Text(strings.get('add_photos').replaceAll(
                                '{count}', '${draft.photos.length}')),
                          ),
                      ],
                    ),
                  ],
                ),
                if (error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    error,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed:
                      draft.submitting || _picking || draft.completedUnavailable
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
                      ? appStrings.publicationAlreadyPublished
                      : draft.outcomeUnknown
                          ? appStrings.checkPublicationStatus
                          : strings.get('publish')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Author edit: category, title and text (photos cannot change, ADR-0026).
class ForumTopicEditScreen extends ConsumerStatefulWidget {
  const ForumTopicEditScreen({super.key, required this.topicId});

  final String topicId;

  @override
  ConsumerState<ForumTopicEditScreen> createState() =>
      _ForumTopicEditScreenState();
}

class _ForumTopicEditScreenState extends ConsumerState<ForumTopicEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  String? _category;
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _fill(ForumTopicData topic) {
    if (_loaded) return;
    _loaded = true;
    _title.text = topic.title;
    _body.text = topic.body ?? topic.preview;
    _category = topic.category;
  }

  Future<void> _save(ForumTopicData original) async {
    final strings = ref.read(forumStringsProvider);
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final category = _category != original.category ? _category : null;
    final title = _title.text.trim() != original.title ? _title.text : null;
    final body =
        _body.text.trim() != (original.body ?? '').trim() ? _body.text : null;
    if (category == null && title == null && body == null) {
      context.pop();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(mushukistanApiProvider).updateForumTopic(
            widget.topicId,
            category: category,
            title: title,
            body: body,
          );
      ref.read(postMutationRevisionProvider.notifier).state++;
      ref.invalidate(forumTopicProvider(widget.topicId));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      context.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.get('saved'))));
    } catch (_) {
      if (mounted) setState(() => _error = strings.get('save_failed'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(forumStringsProvider);
    final topicAsync = ref.watch(forumTopicProvider(widget.topicId));
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('edit_topic'))),
      body: topicAsync.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            isPublicationUnavailable(error, 'FORUM_TOPIC_NOT_FOUND')
                ? AppStatePanel(
                    icon: Icons.cloud_off_outlined,
                    title: strings.get('unavailable'),
                  )
                // A network or server failure can pass: offer Retry (APP-09).
                : AppStatePanel(
                    icon: Icons.cloud_off_outlined,
                    title: ref.watch(appStringsProvider).loadFailed(error,
                        otherwise: strings.get('load_failed')),
                    action: FilledButton(
                      onPressed: () =>
                          ref.invalidate(forumTopicProvider(widget.topicId)),
                      child: Text(strings.get('retry')),
                    ),
                  ),
        data: (topic) {
          _fill(topic);
          return AppContentWidth(
            maxWidth: AppWidths.readable,
            child: Form(
              key: _formKey,
              // UX-15: an error goes away as soon as its field is fixed.
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.screen, vertical: AppSpacing.lg),
                children: [
                  ForumCategoryField(
                    strings: strings,
                    value: _category,
                    enabled: !_saving,
                    onChanged: (value) => setState(() => _category = value),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextFormField(
                    controller: _title,
                    enabled: !_saving,
                    maxLength: forumTitleMaxLength,
                    maxLengthEnforcement: MaxLengthEnforcement.none,
                    decoration:
                        InputDecoration(labelText: strings.get('topic_title')),
                    validator: (value) => validateForumTitle(strings, value),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _body,
                    enabled: !_saving,
                    minLines: 5,
                    maxLines: 12,
                    maxLength: forumBodyMaxLength,
                    maxLengthEnforcement: MaxLengthEnforcement.none,
                    decoration: InputDecoration(
                      labelText: strings.get('topic_body'),
                      alignLabelWithHint: true,
                    ),
                    validator: (value) => validateForumBody(strings, value),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(_error!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  FilledButton(
                    onPressed: _saving ? null : () => unawaited(_save(topic)),
                    child: Text(strings.get('save')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The section (category) picker shared by create and edit.
class ForumCategoryField extends StatelessWidget {
  const ForumCategoryField({
    super.key,
    required this.strings,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final ForumStrings strings;
  final String? value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: strings.get('category')),
      items: [
        for (final key in forumCategoryKeys)
          DropdownMenuItem(value: key, child: Text(strings.category(key))),
      ],
      onChanged: enabled
          ? (selected) {
              if (selected != null) onChanged(selected);
            }
          : null,
      validator: (selected) =>
          selected == null ? strings.get('category_required') : null,
    );
  }
}
