import 'package:flutter_riverpod/flutter_riverpod.dart';

final feedScrollToTopRequestsProvider = StateProvider<int>((ref) => 0);

/// A tap on the Forum tab while on the Forum list: scroll to the top and reload (E2E-06).
final forumScrollToTopRequestsProvider = StateProvider<int>((ref) => 0);

/// The Forum tab was opened from another tab: reload the list if it is stale (E2E-06).
final forumTabEntriesProvider = StateProvider<int>((ref) => 0);
