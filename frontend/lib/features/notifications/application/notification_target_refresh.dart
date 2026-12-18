import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../adoption_posts/presentation/screens/adoption_post_detail_screen.dart';
import '../../comments/presentation/screens/comments_screen.dart';
import '../../forum/presentation/screens/forum_topic_detail_screen.dart';
import '../../lost_pets/presentation/screens/lost_pet_detail_screen.dart';
import '../../posts/presentation/screens/post_detail_screen.dart';
import '../../profile/presentation/screens/public_profile_screen.dart';
import '../data/notification_api.dart';

/// A push was tapped for the page that is already on screen: reload that page's publication and
/// replies instead of showing what was loaded before the reply arrived (RET-05).
void refreshNotificationTarget(WidgetRef ref, Uri target) {
  ref.invalidate(unreadNotificationCountProvider);
  final segments = target.pathSegments;
  if (segments.length == 2) {
    final id = segments[1];
    switch (segments[0]) {
      case 'posts':
        ref.invalidate(postDetailProvider(id));
        ref.invalidate(commentsProvider(id));
      case 'lost-pets':
        ref.invalidate(lostPetDetailProvider(id));
        ref.invalidate(lostPetCommentsProvider(id));
      case 'adoption-posts':
        ref.invalidate(adoptionPostDetailProvider(id));
        ref.invalidate(adoptionPostCommentsProvider(id));
      case 'users':
        // A friend request or acceptance for the profile on screen.
        ref.invalidate(publicProfileProvider(id));
    }
  } else if (segments.length == 3 &&
      segments[0] == 'forum' &&
      segments[1] == 'topics') {
    refreshForumTopic(ref, segments[2]);
  }
}
