import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/edge_fade.dart';
import '../screens/my_activity_screen.dart';
import '../screens/user_activity_screen.dart';
import 'profile_components.dart';

/// The publication types that have a tab on the user's own profile, in order.
/// Forum topics have no photo, so they stay a list in Your activities.
enum ProfilePublicationType {
  cats(MyActivityTab.cats),
  needsHelp(MyActivityTab.needsHelp),
  lostPets(MyActivityTab.lostPets),
  rehoming(MyActivityTab.rehoming);

  const ProfilePublicationType(this.activityTab);

  /// The types another user's profile can show: only posts have a list that
  /// is public per author (`users/{id}/posts`); lost-pet and rehoming
  /// listings are listed per author for their owner alone.
  static const public = [cats, needsHelp];

  /// The full list of this type in Your activities.
  final MyActivityTab activityTab;

  String emptyMessage(AppStrings strings) => switch (this) {
        cats => strings.noCatPostsYet,
        needsHelp => strings.noNeedsHelpPostsYet,
        lostPets => strings.noLostPetsYet,
        rehoming => strings.noAdoptionPostsYet,
      };

  /// Lost-pet and help lists get the quiet empty note: no mascot.
  bool get playful => this == cats || this == rehoming;

  IconData get icon => switch (this) {
        cats => Icons.pets_outlined,
        needsHelp => Icons.volunteer_activism_outlined,
        lostPets => Icons.search_outlined,
        rehoming => Icons.home_outlined,
      };
}

/// One tile of the profile grid.
class ProfilePublication {
  const ProfilePublication({
    required this.id,
    required this.title,
    required this.route,
    this.photoUrl,
  });

  final String id;

  /// Null when the publication has no name of its own (an unnamed cat).
  final String? title;
  final String? photoUrl;

  /// The existing detail route of the publication.
  final String route;
}

/// The first page of one type of the user's publications.
class ProfilePublicationPage {
  const ProfilePublicationPage({required this.items, required this.hasMore});

  final List<ProfilePublication> items;

  /// The server has more than this page, so the count is a lower bound.
  final bool hasMore;

  String get countLabel => hasMore ? '${items.length}+' : '${items.length}';
}

typedef ProfilePublicationsQuery = ({
  String userId,
  ProfilePublicationType type
});

String? _photo(String? thumbUrl, String photoUrl) {
  final thumb = thumbUrl?.trim();
  if (thumb != null && thumb.isNotEmpty) return thumb;
  final photo = photoUrl.trim();
  return photo.isEmpty ? null : photo;
}

/// A user's publications of one type (first page only): posts from the
/// per-author list, which is public; lost-pet and rehoming listings from the
/// signed-in user's own "my ..." lists, so those two are for the own profile.
final profilePublicationsProvider = FutureProvider.autoDispose
    .family<ProfilePublicationPage, ProfilePublicationsQuery>(
        (ref, query) async {
  Future<ProfilePublicationPage> posts(String kind) async {
    final page = await ref.watch(
      userPostsProvider((userId: query.userId, kind: kind)).future,
    );
    return ProfilePublicationPage(
      hasMore: page.nextCursor != null,
      items: [
        for (final post in page.items)
          ProfilePublication(
            id: post.id,
            title: post.cat.name,
            photoUrl: _photo(post.thumbUrl, post.photoUrl),
            route: '/posts/${post.id}',
          ),
      ],
    );
  }

  switch (query.type) {
    case ProfilePublicationType.cats:
      return posts('observation');
    case ProfilePublicationType.needsHelp:
      return posts('needs_help');
    case ProfilePublicationType.lostPets:
      ref.watch(postMutationRevisionProvider);
      final deleted = ref.watch(deletedLostPetIdsProvider);
      final page = await ref.watch(mushukistanApiProvider).listMyLostPets();
      return ProfilePublicationPage(
        hasMore: page.nextCursor != null,
        items: [
          for (final pet in page.items)
            if (!deleted.contains(pet.id))
              ProfilePublication(
                id: pet.id,
                title: pet.petName,
                photoUrl: _photo(pet.thumbUrl, pet.photoUrl),
                route: '/lost-pets/${pet.id}',
              ),
        ],
      );
    case ProfilePublicationType.rehoming:
      ref.watch(postMutationRevisionProvider);
      final deleted = ref.watch(deletedAdoptionIdsProvider);
      final page =
          await ref.watch(mushukistanApiProvider).listMyAdoptionPosts();
      return ProfilePublicationPage(
        hasMore: page.nextCursor != null,
        items: [
          for (final post in page.items)
            if (!deleted.contains(post.id))
              ProfilePublication(
                id: post.id,
                title: post.petName,
                photoUrl: _photo(post.thumbUrl, post.photoUrl),
                route: '/adoption-posts/${post.id}',
              ),
        ],
      );
  }
});

/// The side padding of the tab pills and the grid.
const _side = AppSpacing.screen;

/// The air on each side of a tab pill's label.
const _pillPadding = 14.0;

/// A user's publications on a profile («Соседи»): one pill tab per type,
/// with its count once loaded, over a three-column photo grid. The grid shows the newest
/// few; "See all" opens the full list (Your activities on the own profile).
class ProfilePublicationTabs extends ConsumerStatefulWidget {
  const ProfilePublicationTabs({
    super.key,
    required this.userId,
    this.types = ProfilePublicationType.values,
    this.seeAllLocation,
  });

  /// Tiles shown per tab before "See all": three rows.
  static const previewCount = 9;

  final String userId;

  /// The tabs, in order. Another user's profile passes
  /// [ProfilePublicationType.public].
  final List<ProfilePublicationType> types;

  /// Where "See all" of a tab leads. Null opens the tab's list in Your
  /// activities, which is right for the user's own profile only.
  final String Function(ProfilePublicationType type)? seeAllLocation;

  @override
  ConsumerState<ProfilePublicationTabs> createState() =>
      _ProfilePublicationTabsState();
}

class _ProfilePublicationTabsState extends ConsumerState<ProfilePublicationTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: widget.types.length,
    vsync: this,
  )..addListener(_onTabChanged);
  int _index = 0;

  /// The tabs opened so far. Only their lists are requested: the profile
  /// opens with one request, and each other tab loads when first chosen.
  late final _opened = <ProfilePublicationType>{widget.types.first};

  void _onTabChanged() {
    if (_tabs.index == _index) return;
    setState(() {
      _index = _tabs.index;
      _opened.add(widget.types[_index]);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  ProfilePublicationsQuery _query(ProfilePublicationType type) =>
      (userId: widget.userId, type: type);

  void _retry(ProfilePublicationType type) {
    final kind = switch (type) {
      ProfilePublicationType.cats => 'observation',
      ProfilePublicationType.needsHelp => 'needs_help',
      _ => null,
    };
    if (kind != null) {
      ref.invalidate(userPostsProvider((userId: widget.userId, kind: kind)));
    }
    ref.invalidate(profilePublicationsProvider(_query(type)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pages = {
      for (final type in _opened)
        type: ref.watch(profilePublicationsProvider(_query(type))),
    };
    // A tab shows its count once its list has loaded.
    final labels = [
      for (final type in widget.types)
        [
          type.activityTab.label(strings),
          if (pages[type]?.valueOrNull case final page?) page.countLabel,
        ].join(' '),
    ];
    final selected = widget.types[_index];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The tabs are pills («Соседи»): each as wide as its label, apricot
        // behind the open one, no underline; they scroll when they do not
        // fit, with a short fade at an edge that has more tabs. Styled here,
        // not in the app's tab bar theme.
        EdgeFade(
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: const EdgeInsets.symmetric(horizontal: _side),
            labelPadding:
                const EdgeInsets.symmetric(horizontal: _pillPadding),
            indicator: ShapeDecoration(
              color: AppColors.of(context).activePill,
              shape: const StadiumBorder(),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorPadding: const EdgeInsets.symmetric(vertical: 2),
            dividerHeight: 0,
            labelColor: colors.onSurface,
            unselectedLabelColor: colors.onSurfaceVariant,
            labelStyle: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w800),
            unselectedLabelStyle: theme.textTheme.labelLarge,
            tabs: [
              for (final (index, type) in widget.types.indexed)
                Tab(
                  key: ValueKey(
                      'profile-publications-tab-${type.activityTab.query}'),
                  height: AppSizes.touch,
                  text: labels[index],
                ),
            ],
          ),
        ),
        pages[selected]!.when(
          skipLoadingOnRefresh: true,
          data: (page) {
            if (page.items.isEmpty) {
              // The header board already has the screen's stickers.
              return AppEmptyState(
                title: strings.emptyListTitle,
                message: selected.emptyMessage(strings),
                icon: selected.icon,
                playful: selected.playful,
                stickers: false,
              );
            }
            final shown = page.items
                .take(ProfilePublicationTabs.previewCount)
                .toList(growable: false);
            final more = page.hasMore || page.items.length > shown.length;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _side),
                  child: ProfilePublicationGrid(
                    key: ValueKey('profile-publications-grid-'
                        '${selected.activityTab.query}'),
                    children: [
                      for (final item in shown)
                        ProfilePublicationTile(
                          key: ValueKey('profile-publication-${item.id}'),
                          title: item.title ?? strings.unnamedCat,
                          photoUrl: item.photoUrl,
                          icon: selected.icon,
                          onTap: () => context.push(item.route),
                        ),
                    ],
                  ),
                ),
                if (more)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.screen,
                      vertical: AppSpacing.sm,
                    ),
                    child: Center(
                      child: TextButton(
                        key: const ValueKey('profile-publications-see-all'),
                        onPressed: () => context.push(
                          widget.seeAllLocation?.call(selected) ??
                              selected.activityTab.location,
                        ),
                        child: Text(strings.seeAll),
                      ),
                    ),
                  ),
              ],
            );
          },
          // A quiet row of empty tiles holds the place while the list loads.
          loading: () => ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _side),
              child: ProfilePublicationGrid(
                key: const ValueKey('profile-publications-loading'),
                children: [
                  for (var i = 0; i < ProfilePublicationGrid.columns; i++)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius:
                            BorderRadius.circular(AppRadii.mattedPhoto),
                      ),
                    ),
                ],
              ),
            ),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.screen,
              vertical: AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.loadFailed(error),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                TextButton(
                  onPressed: () => _retry(selected),
                  child: Text(strings.retry),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
