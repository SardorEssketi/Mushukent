import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../application/friends.dart';
import '../widgets/friend_action_button.dart';
import '../widgets/profile_components.dart';

/// The signed-in user's friends and the requests sent to them
/// (docs/FRIENDS.md). Nobody else can see this list.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  /// People with a request or removal in flight.
  final Set<String> _busy = <String>{};

  /// Friends loaded after the first page, and the cursor of the next one.
  ApiPage<FriendData>? _firstPage;
  final List<FriendData> _more = <FriendData>[];
  String? _cursor;
  bool _loadingMore = false;

  /// Rows already handled here, hidden until the lists load again.
  final Set<String> _hiddenRequests = <String>{};
  final Set<String> _hiddenFriends = <String>{};

  Future<void> _act(
    String userId,
    Future<void> Function(MushukistanApi api) call, {
    required void Function() hide,
    String? done,
  }) async {
    if (_busy.contains(userId)) return;
    final strings = ref.read(appStringsProvider);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy.add(userId);
      hide();
    });
    try {
      await call(ref.read(mushukistanApiProvider));
      if (!mounted) return;
      refreshAfterFriendChange(ref);
      if (done != null) {
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hiddenRequests.remove(userId);
        _hiddenFriends.remove(userId);
      });
      messenger.showSnackBar(
        SnackBar(content: Text(strings.couldNotUpdateFriendship)),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(userId));
    }
  }

  void _accept(FriendRequestData request, AppStrings strings) => _act(
        request.id,
        (api) => api.acceptFriendRequest(request.id),
        hide: () => _hiddenRequests.add(request.id),
        done: strings.nowFriends,
      );

  void _decline(FriendRequestData request, AppStrings strings) => _act(
        request.id,
        (api) => api.declineFriendRequest(request.id),
        hide: () => _hiddenRequests.add(request.id),
        done: strings.friendRequestDeclined,
      );

  Future<void> _remove(FriendData friend, AppStrings strings) async {
    final confirmed = await confirmFriendChange(
      context,
      title: strings.removeFriendTitle,
      message: strings.removeFriendMessage,
      confirmLabel: strings.removeFriend,
      keepLabel: strings.keepAsIs,
    );
    if (!confirmed || !mounted) return;
    await _act(
      friend.id,
      (api) => api.removeFriend(friend.id),
      hide: () => _hiddenFriends.add(friend.id),
      done: strings.friendRemoved,
    );
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (_loadingMore || cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page =
          await ref.read(mushukistanApiProvider).listFriends(cursor: cursor);
      if (!mounted) return;
      setState(() {
        _more.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ref.read(appStringsProvider).couldNotLoadSection),
        ));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(myFriendsProvider);
    ref.invalidate(incomingFriendRequestsProvider);
    try {
      await Future.wait<Object>([
        ref.read(myFriendsProvider.future),
        ref.read(incomingFriendRequestsProvider.future),
      ]);
    } catch (_) {
      // The page shows the error; pull to refresh again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final friendsAsync = ref.watch(myFriendsProvider);
    final requestsAsync = ref.watch(incomingFriendRequestsProvider);
    final firstPage = friendsAsync.valueOrNull;
    if (firstPage != null && !identical(firstPage, _firstPage)) {
      // A fresh first page replaces whatever was paged or hidden before.
      _firstPage = firstPage;
      _more.clear();
      _cursor = firstPage.nextCursor;
      _hiddenFriends.clear();
    }
    if (requestsAsync.hasValue && !requestsAsync.isLoading) {
      _hiddenRequests.removeWhere(
        (id) => !requestsAsync.value!.items.any((item) => item.id == id),
      );
    }
    final requests = [
      for (final item in [...?requestsAsync.valueOrNull?.items])
        if (!_hiddenRequests.contains(item.id)) item,
    ];
    final friends = [
      for (final item in [...?firstPage?.items, ..._more])
        if (!_hiddenFriends.contains(item.id)) item,
    ];

    Widget body;
    if (firstPage == null && friendsAsync.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (firstPage == null && friendsAsync.hasError) {
      body = AppStatePanel(
        icon: Icons.error_outline,
        title: strings.couldNotLoadSection,
        action: FilledButton(
          onPressed: _refresh,
          child: Text(strings.retry),
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          children: [
            if (requests.isNotEmpty) ...[
              _SectionTitle(strings.friendRequestsTitle),
              for (final request in requests)
                _PersonRow(
                  key: ValueKey('friend-request-${request.id}'),
                  name: request.name ?? strings.unnamedUser,
                  avatarUrl: request.avatarUrl,
                  onTap: () => context.push('/users/${request.id}'),
                  trailing: Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      FilledButton(
                        key: ValueKey('friend-request-accept-${request.id}'),
                        style: AppButtonStyles.compact(context),
                        onPressed: _busy.contains(request.id)
                            ? null
                            : () => _accept(request, strings),
                        child: Text(strings.acceptFriendRequest),
                      ),
                      IconButton(
                        key: ValueKey('friend-request-decline-${request.id}'),
                        tooltip: strings.declineFriendRequest,
                        onPressed: _busy.contains(request.id)
                            ? null
                            : () => _decline(request, strings),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
            ],
            _SectionTitle(strings.yourFriends),
            if (friends.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screen,
                ),
                child: AppEmptyState(
                  icon: Icons.people_outline,
                  playful: false,
                  stickers: false,
                  title: strings.emptyListTitle,
                  message: strings.friendsEmpty,
                ),
              )
            else
              for (final friend in friends)
                _PersonRow(
                  key: ValueKey('friend-${friend.id}'),
                  name: friend.name ?? strings.unnamedUser,
                  avatarUrl: friend.avatarUrl,
                  onTap: () => context.push('/users/${friend.id}'),
                  trailing: IconButton(
                    key: ValueKey('friend-remove-${friend.id}'),
                    tooltip: strings.removeFriend,
                    onPressed: _busy.contains(friend.id)
                        ? null
                        : () => _remove(friend, strings),
                    icon: const Icon(Icons.person_remove_outlined),
                  ),
                ),
            if (_cursor != null)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Center(
                  child: _loadingMore
                      ? const CircularProgressIndicator()
                      : OutlinedButton(
                          onPressed: _loadMore,
                          child: Text(strings.loadMoreFriends),
                        ),
                ),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/profile'),
        title: Text(strings.friends),
      ),
      body: AppContentWidth(maxWidth: AppWidths.compact, child: body),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screen,
        AppSpacing.lg,
        AppSpacing.screen,
        AppSpacing.xs,
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.name,
    required this.onTap,
    required this.trailing,
    this.avatarUrl,
  });

  final String name;
  final String? avatarUrl;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      shape: Border(
        bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screen,
        vertical: AppSpacing.xs,
      ),
      leading: ProfileAvatar(name: name, avatarUrl: avatarUrl, size: 40),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
