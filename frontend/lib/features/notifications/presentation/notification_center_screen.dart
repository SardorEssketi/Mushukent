import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/lifecycle/app_resume.dart';
import '../../../core/network/mushukistan_api.dart';
import '../../../core/widgets/app_surface.dart';
import '../data/notification_api.dart';
import 'notification_strings.dart';
import '../../../core/navigation/detail_page_scope.dart';
import 'removal_notice_sheet.dart';

String? notificationTargetPath(String kind, String id) {
  if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) return null;
  return switch (kind) {
    'post' => '/posts/$id',
    'lost_pet' => '/lost-pets/$id',
    'adoption_post' => '/adoption-posts/$id',
    'forum_topic' => '/forum/topics/$id',
    _ => null,
  };
}

class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationCountProvider).valueOrNull ?? 0;
    return IconButton(
      // The tooltip is the button's accessible name: "Notifications" plus the
      // unread count. The badge is visual only; its number used to replace
      // the name for assistive technology.
      tooltip: ref.watch(notificationStringsProvider).bellLabel(unread),
      onPressed: () => context.push('/notifications'),
      icon: ExcludeSemantics(
        child: Badge(
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: const Icon(Icons.notifications_outlined),
        ),
      ),
    );
  }
}

class NotificationCenterScreen extends ConsumerStatefulWidget {
  const NotificationCenterScreen({super.key, this.openNotificationId});

  /// A notice to open once the list is loaded (a tapped removal push, QA P9).
  final String? openNotificationId;

  @override
  ConsumerState<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState
    extends ConsumerState<NotificationCenterScreen> {
  final List<NotificationEntry> _items = [];
  String? _cursor;
  bool _loading = false;
  bool _loaded = false;
  bool _error = false;

  /// Changes whenever the list is loaded or changed by the user, so a background reload that
  /// started earlier can tell that its answer is out of date.
  int _listVersion = 0;
  bool _revalidating = false;

  /// The notification being opened: its row shows a spinner and further taps are ignored
  /// until the target has loaded or failed (APP-09: no double open, visible progress).
  String? _openingId;
  late String? _pendingOpen = widget.openNotificationId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    _listVersion++;
    if (reset) {
      _items.clear();
      _cursor = null;
      _loaded = false;
    }
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final page =
          await ref.read(notificationApiProvider).list(cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _loaded = true;
      });
      final pending = _pendingOpen;
      if (pending != null) {
        _pendingOpen = null;
        for (final entry in page.items) {
          if (entry.id == pending) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_open(entry));
            });
            break;
          }
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Back after a long time away: replace the list with the newest page only once it has
  /// arrived. Unlike a reset, a failure (offline) keeps the list on screen and stays silent.
  ///
  /// It never blocks the user's own loads and actions; if any of them happens meanwhile, its
  /// result is newer and this one is dropped.
  Future<void> _revalidate() async {
    if (_revalidating || _loading || !_loaded) return;
    _revalidating = true;
    final version = _listVersion;
    try {
      final page = await ref.read(notificationApiProvider).list();
      if (!mounted || version != _listVersion || _loading) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _error = false;
      });
    } catch (_) {
      // Keep what is shown; pull-to-refresh is still available.
    } finally {
      _revalidating = false;
    }
  }

  Future<void> _open(NotificationEntry entry) async {
    if (_openingId != null) return;
    setState(() => _openingId = entry.id);
    try {
      await _openTarget(entry);
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  Future<void> _openTarget(NotificationEntry entry) async {
    final api = ref.read(notificationApiProvider);
    try {
      await api.markRead(entry.id);
      ref.invalidate(unreadNotificationCountProvider);
      final index = _items.indexOf(entry);
      if (index >= 0 && mounted) {
        _listVersion++;
        setState(() => _items[index] = entry.markedRead(DateTime.now()));
      }
    } catch (_) {
      // Navigation can still work if marking read is temporarily unavailable.
    }
    // The removed publication is gone: the notice explains why and links the rules (QA P9).
    if (entry.kind == 'publication_removed') {
      if (!mounted) return;
      // Nothing more loads: stop the row's spinner while the sheet is open.
      setState(() => _openingId = null);
      await showRemovalNoticeSheet(context, entry);
      return;
    }
    final path = notificationTargetPath(entry.targetKind, entry.targetId);
    if (path == null) return;
    final destination = entry.kind == 'comment' || entry.kind == 'reply'
        ? '$path?comments=1'
        : path;
    try {
      final content = ref.read(mushukistanApiProvider);
      switch (entry.targetKind) {
        case 'post':
          await content.getPost(entry.targetId);
        case 'lost_pet':
          await content.getLostPet(entry.targetId);
        case 'adoption_post':
          await content.getAdoptionPost(entry.targetId);
        case 'forum_topic':
          await content.getForumTopic(entry.targetId);
      }
      if (mounted) context.push(destination);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  ref.read(notificationStringsProvider).get('unavailable'))),
        );
      }
    }
  }

  Future<void> _markAll() async {
    try {
      await ref.read(notificationApiProvider).markAllRead();
      _listVersion++;
      ref.invalidate(unreadNotificationCountProvider);
      await _load(reset: true);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    listenForStaleResume(ref, () => unawaited(_revalidate()));
    final copy = ref.watch(notificationStringsProvider);
    return Scaffold(
      appBar: AppBar(
        leading: const DetailBackButton(),
        title: Text(copy.get('title')),
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          children: [
            if (_items.any((item) => item.readAt == null))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _markAll,
                  child: Text(copy.get('mark_all')),
                ),
              ),
            for (final entry in _items)
              ListTile(
                leading: Icon(
                  switch (entry.kind) {
                    'nearby_lost_pet' => Icons.pets_outlined,
                    'publication_removed' => Icons.remove_circle_outline,
                    _ => Icons.chat_bubble_outline,
                  },
                ),
                title: Text(
                  copy.forEntry(entry),
                  style: entry.readAt == null
                      ? const TextStyle(fontWeight: FontWeight.bold)
                      : null,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (copy.quote(entry) case final quote?)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 2),
                        child: Text(
                          quote,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface),
                        ),
                      ),
                    Text(
                      '${MaterialLocalizations.of(context).formatMediumDate(entry.createdAt.toLocal())} '
                      '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(entry.createdAt.toLocal()))}',
                    ),
                  ],
                ),
                trailing: _openingId == entry.id
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : entry.readAt == null
                        ? Icon(Icons.circle,
                            size: 10,
                            color: Theme.of(context).colorScheme.primary)
                        : null,
                onTap: () => _open(entry),
              ),
            if (_loaded && _items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: AppStatePanel(
                  icon: Icons.notifications_none_rounded,
                  title: copy.get('empty'),
                  message: copy.get('empty_hint'),
                ),
              ),
            if (_error)
              Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(copy.get('error')),
                ),
              ),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_cursor != null && !_loading)
              Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(copy.get('load_more')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
