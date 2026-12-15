import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../adoption_posts/presentation/screens/my_adoption_posts_screen.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../forum/presentation/screens/my_forum_topics_list.dart';
import '../../../lost_pets/presentation/screens/my_lost_pets_screen.dart';
import 'user_activity_screen.dart';
import '../../../../core/widgets/app_back_button.dart';

/// The tabs of [MyActivityScreen], in order. [query] is the `?tab=` value of
/// `/profile/activity`.
enum MyActivityTab {
  cats('cats'),
  needsHelp('needs-help'),
  lostPets('lost-pets'),
  rehoming('rehoming'),
  forum('forum');

  const MyActivityTab(this.query);

  final String query;

  String get location => '/profile/activity?tab=$query';

  /// Unknown or missing values open the first tab.
  static MyActivityTab fromQuery(String? value) => MyActivityTab.values
      .firstWhere((tab) => tab.query == value, orElse: () => cats);

  String label(AppStrings strings) => switch (this) {
        cats => strings.activityTabCats,
        needsHelp => strings.activityTabNeedsHelp,
        lostPets => strings.activityTabLostPets,
        rehoming => strings.activityTabRehoming,
        forum => strings.activityTabForum,
      };
}

/// "Your activities": the user's own cat posts, needs-help posts, lost-pet
/// reports, rehoming posts and forum topics (UX-01), one tab each. Each tab is the same list the
/// old separate screens showed; a tab is built (and loads) only when first
/// opened and then stays alive, keeping its scroll position.
///
/// Opened without a tab (from the Profile), it moves to the first tab that has something in it
/// (QA P25: someone with only a lost-pet report used to land on "no cat posts yet").
class MyActivityScreen extends ConsumerStatefulWidget {
  const MyActivityScreen({
    super.key,
    this.initialTab = MyActivityTab.cats,
    this.openFirstWithItems = false,
  });

  final MyActivityTab initialTab;

  /// True when no tab was asked for: look for the first tab with items.
  final bool openFirstWithItems;

  @override
  ConsumerState<MyActivityScreen> createState() => _MyActivityScreenState();
}

class _MyActivityScreenState extends ConsumerState<MyActivityScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: MyActivityTab.values.length,
    vsync: this,
    initialIndex: widget.initialTab.index,
  );

  @override
  void initState() {
    super.initState();
    if (widget.openFirstWithItems) _openFirstWithItems();
  }

  Future<void> _openFirstWithItems() async {
    final api = ref.read(mushukistanApiProvider);
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    Future<bool> has(Future<List<Object?>> items) =>
        items.then((list) => list.isNotEmpty).catchError((_) => false);
    // One item per list, all at once; a failed check counts as empty.
    final found = await Future.wait([
      has(api
          .listUserPosts(userId, limit: 1, kind: 'observation')
          .then((page) => page.items)),
      has(api
          .listUserPosts(userId, limit: 1, kind: 'needs_help')
          .then((page) => page.items)),
      has(api.listMyLostPets(limit: 1).then((page) => page.items)),
      has(api.listMyAdoptionPosts(limit: 1).then((page) => page.items)),
      has(api.listForumTopics(limit: 1, mine: true).then((page) => page.items)),
    ]);
    final first = found.indexOf(true);
    // Leave a tab the user has already chosen alone.
    if (!mounted || first <= 0 || _tabs.index != widget.initialTab.index) {
      return;
    }
    _tabs.animateTo(first);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Widget _list(MyActivityTab tab, String userId) => switch (tab) {
        MyActivityTab.cats => UserPostsScreen(
            userId: userId,
            isCurrentUser: true,
            kind: 'observation',
            embedded: true,
          ),
        MyActivityTab.needsHelp => UserPostsScreen(
            userId: userId,
            isCurrentUser: true,
            kind: 'needs_help',
            embedded: true,
          ),
        MyActivityTab.lostPets => const MyLostPetsScreen(embedded: true),
        MyActivityTab.rehoming => const MyAdoptionPostsScreen(embedded: true),
        MyActivityTab.forum => const MyForumTopicsList(),
      };

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final userId = ref.watch(currentUserProvider)?.id ?? '';
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/profile'),
        title: Text(strings.yourActivities),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final tab in MyActivityTab.values)
              Tab(
                key: ValueKey('my-activity-tab-${tab.query}'),
                text: tab.label(strings),
              ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final tab in MyActivityTab.values)
            _KeepAlive(
              key: ValueKey('my-activity-page-${tab.query}'),
              child: _list(tab, userId),
            ),
        ],
      ),
    );
  }
}

/// Keeps a tab's list (state, loaded pages, scroll position) once built.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({super.key, required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
