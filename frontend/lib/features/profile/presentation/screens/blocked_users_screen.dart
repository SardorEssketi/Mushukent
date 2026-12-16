import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/network/mushukistan_api.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/widgets/app_components.dart';
import '../../../../core/widgets/app_empty_state.dart';
import '../../../../core/widgets/app_surface.dart';
import '../../application/blocking.dart';
import '../../../../core/widgets/app_back_button.dart';

final blockedUsersProvider =
    FutureProvider.autoDispose<List<BlockedUserData>>((ref) {
  return ref.watch(mushukistanApiProvider).listBlockedUsers();
});

class BlockedUsersScreen extends ConsumerStatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  ConsumerState<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends ConsumerState<BlockedUsersScreen> {
  final Set<String> _unblocking = <String>{};

  Future<void> _unblock(BlockedUserData user) async {
    if (_unblocking.contains(user.id)) return;
    final strings = ref.read(appStringsProvider);
    setState(() => _unblocking.add(user.id));
    try {
      await ref.read(mushukistanApiProvider).unblockUser(user.id);
      refreshAfterBlockChange(ref);
      ref.invalidate(blockedUsersProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(strings.userUnblocked)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(strings.couldNotUpdateBlock)));
      }
    } finally {
      if (mounted) setState(() => _unblocking.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final blocked = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(fallbackLocation: '/profile/settings'),
        title: Text(strings.blockedUsers),
      ),
      body: blocked.when(
        data: (users) {
          if (users.isEmpty) {
            return AppEmptyState(
              icon: Icons.block_outlined,
              title: strings.emptyListTitle,
              message: strings.blockedUsersEmpty,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(blockedUsersProvider.future),
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: users.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final user = users[index];
                final name = user.name ?? strings.unnamedUser;
                return ListTile(
                  shape: const RoundedRectangleBorder(),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.screen,
                    vertical: AppSpacing.xs,
                  ),
                  leading: CircleAvatar(
                    backgroundImage: user.avatarUrl == null
                        ? null
                        : NetworkImage(user.avatarUrl!),
                    child: user.avatarUrl == null
                        ? Text(name.characters.first.toUpperCase())
                        : null,
                  ),
                  title: Text(name),
                  trailing: OutlinedButton(
                    style: AppButtonStyles.small(context),
                    onPressed: _unblocking.contains(user.id)
                        ? null
                        : () => _unblock(user),
                    child: Text(strings.unblockUser),
                  ),
                );
              },
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => AppStatePanel(
          icon: Icons.error_outline,
          title: strings.couldNotLoadSection,
          action: FilledButton(
            onPressed: () => ref.invalidate(blockedUsersProvider),
            child: Text(strings.retry),
          ),
        ),
      ),
    );
  }
}
