import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_analytics.dart';

/// Records [event] once, when this page is first shown (ADR-0027). Rebuilds do not repeat it.
class TrackOnShow extends ConsumerStatefulWidget {
  const TrackOnShow({
    super.key,
    required this.event,
    this.properties = const {},
    required this.child,
  });

  final String event;
  final Map<String, Object> properties;
  final Widget child;

  @override
  ConsumerState<TrackOnShow> createState() => _TrackOnShowState();
}

class _TrackOnShowState extends ConsumerState<TrackOnShow> {
  @override
  void initState() {
    super.initState();
    ref.read(appAnalyticsProvider).track(widget.event, widget.properties);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The part of the app a guest was in when sign-in became necessary: a route section for
/// `auth_gate_shown`, never the address itself (it contains ids).
String authGateTrigger(String? redirect) {
  final path = Uri.tryParse(redirect ?? '')?.path ?? '';
  if (path.startsWith('/forum/topics/')) return 'forum_topic';
  if (path.startsWith('/forum')) return 'forum';
  if (path.startsWith('/posts/') || path.startsWith('/add')) return 'post';
  if (path.startsWith('/lost-pets')) return 'lost_pet';
  if (path.startsWith('/adoption-posts')) return 'adoption_post';
  if (path.startsWith('/map')) return 'map';
  if (path.startsWith('/feed')) return 'feed';
  if (path.startsWith('/profile') || path.startsWith('/users/')) {
    return 'profile';
  }
  return 'other';
}
