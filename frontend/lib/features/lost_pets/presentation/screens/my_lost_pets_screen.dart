import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_remote_image.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../notifications/application/notification_push.dart';

class MyLostPetsScreen extends ConsumerStatefulWidget {
  const MyLostPetsScreen({super.key, this.embedded = false});

  /// Inside the Your activity tabs: only the list, the tab screen owns the
  /// app bar.
  final bool embedded;

  @override
  ConsumerState<MyLostPetsScreen> createState() => _MyLostPetsScreenState();
}

class _MyLostPetsScreenState extends ConsumerState<MyLostPetsScreen> {
  final List<LostPetData> _items = [];
  String? _cursor;
  bool _loading = false;
  bool _loaded = false;
  bool _error = false;
  bool _resetQueued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load(reset: true);
      // Natural moment for the deferred, one-time notification prompt.
      if (mounted) unawaited(askForNotificationsOnce(context, ref));
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted) return;
    if (_loading) {
      if (reset) _resetQueued = true;
      return;
    }
    setState(() {
      _loading = true;
      _error = false;
      if (reset) {
        _cursor = null;
      }
    });
    try {
      final page = await ref.read(mushukistanApiProvider).listMyLostPets(
            cursor: _cursor,
          );
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_resetQueued) {
          _resetQueued = false;
          unawaited(_load(reset: true));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final lostPetOverrides = ref.watch(lostPetMutationOverridesProvider);
    final deletedLostPetIds = ref.watch(deletedLostPetIdsProvider);
    ref.listen<int>(postMutationRevisionProvider, (previous, next) {
      if (previous != next) _load(reset: true);
    });
    final visibleItems = _items
        .where((pet) => !deletedLostPetIds.contains(pet.id))
        .map((pet) =>
            _error || _loading ? (lostPetOverrides[pet.id] ?? pet) : pet)
        .toList(growable: false);
    final body = RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: _loaded &&
              visibleItems.isEmpty &&
              !_loading &&
              !_error &&
              _cursor == null
          // Centred like the other "My ..." activity lists; still
          // scrollable so pull-to-refresh works on the empty screen.
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppEmptyState(
                    key: const ValueKey('my-activity-empty'),
                    // Lost-pet list: no mascot.
                    icon: Icons.search_outlined,
                    playful: false,
                    title: strings.emptyListTitle,
                    message: strings.noLostPetsYet,
                  ),
                ),
              ],
            )
          : ListView(
              key: const PageStorageKey('my-lost-pets-list'),
              padding: const EdgeInsets.all(AppSpacing.screen),
              children: [
                for (final pet in visibleItems)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: AppCard(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      onTap: () => context.push('/lost-pets/${pet.id}'),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadii.photo),
                            child: AppRemoteImage(
                              pet.thumbUrl ?? pet.photoUrl,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                width: 56,
                                height: 56,
                                child: Icon(Icons.pets_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pet.petName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                                const SizedBox(height: AppSpacing.xxs),
                                // The status is a word; the colour only supports it.
                                Text(
                                  pet.isResolved
                                      ? strings.reunitedLostPet
                                      : strings.activeLostPet,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: (pet.isResolved
                                            ? colors.home
                                            : colors.lost)
                                        .onTint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_error)
                  TextButton(
                    onPressed: () => _load(reset: !_loaded),
                    child: Text(strings.retry),
                  ),
                if (_loading) const Center(child: CircularProgressIndicator()),
                if (!_loading && _cursor != null)
                  TextButton(
                    onPressed: _load,
                    child: Text(strings.loadMoreLostPets),
                  ),
              ],
            ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text(strings.myLostPets)),
      body: body,
    );
  }
}
