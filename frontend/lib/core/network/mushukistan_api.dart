import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http_parser/http_parser.dart';

import 'api_client.dart';

final mushukistanApiProvider = Provider<MushukistanApi>((ref) {
  return MushukistanApi(
    client: ref.watch(apiClientProvider),
  );
});

/// A lightweight invalidation signal shared by every post surface.
final postMutationRevisionProvider = StateProvider<int>((ref) => 0);

/// Save/unsave results not yet reflected in cached feed or detail data,
/// keyed by post id (true = saved).
final savedPostOverridesProvider =
    StateProvider<Map<String, bool>>((ref) => const {});

/// Lost Pets resolved in this app session stay hidden while Map refreshes.
final resolvedLostPetIdsProvider = StateProvider<Set<String>>((ref) => {});

/// Successful Lost Pet mutations stay visible locally if refreshes fail.
final lostPetMutationOverridesProvider =
    StateProvider<Map<String, LostPetData>>((ref) => const {});
final deletedLostPetIdsProvider = StateProvider<Set<String>>((ref) => const {});

/// Successful Rehoming mutations stay visible locally if refreshes fail.
final adoptionMutationOverridesProvider =
    StateProvider<Map<String, AdoptionPostData>>((ref) => const {});
final deletedAdoptionIdsProvider =
    StateProvider<Set<String>>((ref) => const {});
final resolvedAdoptionIdsProvider =
    StateProvider<Set<String>>((ref) => const {});

class MushukistanApi {
  MushukistanApi({required MushukistanApiClient client}) : _client = client;

  final MushukistanApiClient _client;

  Uri? get baseUri => _client.baseUri;

  Future<ApiPage<CatSummary>> listCats({
    String filter = 'nearby',
    double? lat,
    double? lon,
    int? radiusMeters,
    String? bbox,
    int limit = 20,
    String? cursor,
    String? kind,
  }) {
    return _client.get<ApiPage<CatSummary>>(
      'cats',
      queryParameters: <String, dynamic>{
        'filter': filter,
        if (lat != null) 'lat': lat,
        if (lon != null) 'lon': lon,
        if (radiusMeters != null) 'radius_meters': radiusMeters,
        if (bbox != null) 'bbox': bbox,
        if (kind != null) 'kind': kind,
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CatSummary.fromJson(item),
      ),
    );
  }

  Future<ApiPage<PlaceSummary>> listPlaces({
    List<String>? categories,
    double? lat,
    double? lon,
    int? radiusMeters,
    String? bbox,
    int limit = 100,
    bool mapOnly = false,
  }) {
    return _client.get<ApiPage<PlaceSummary>>(
      'places',
      // Signed-in users send their token so these count against their own rate-limit
      // bucket instead of the shared per-IP one (load audit FIX-7).
      authenticated: true,
      queryParameters: <String, dynamic>{
        if (categories != null && categories.isNotEmpty) 'category': categories,
        if (lat != null) 'lat': lat,
        if (lon != null) 'lon': lon,
        if (radiusMeters != null) 'radius_meters': radiusMeters,
        if (bbox != null) 'bbox': bbox,
        if (mapOnly) 'map_only': true,
        'limit': limit,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => PlaceSummary.fromJson(item),
      ),
    );
  }

  Future<PlaceSummary> getPlace(String placeId) {
    return _client.get<PlaceSummary>(
      'places/$placeId',
      authenticated: true, // own rate-limit bucket (FIX-7)
      decoder: (json) => PlaceSummary.fromJson(json),
    );
  }

  Future<ApiPage<FeedItem>> listFeed({
    String filter = 'recent',
    String? popularPeriod,
    double? lat,
    double? lon,
    int? radiusMeters,
    int limit = 20,
    String? cursor,
    bool includeViewerContext = true,
  }) {
    return _client.get<ApiPage<FeedItem>>(
      'feed',
      authenticated: includeViewerContext,
      queryParameters: <String, dynamic>{
        'filter': filter,
        if (popularPeriod != null) 'popular_period': popularPeriod,
        if (lat != null) 'lat': lat,
        if (lon != null) 'lon': lon,
        if (radiusMeters != null) 'radius_meters': radiusMeters,
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => FeedItem.fromJson(item),
      ),
    );
  }

  Future<PostDetail> getPost(
    String postId, {
    bool includeViewerContext = true,
  }) {
    return _client.get<PostDetail>(
      'posts/$postId',
      authenticated: includeViewerContext,
      decoder: (json) => PostDetail.fromJson(json),
    );
  }

  Future<LostPetData> getLostPet(String lostPetId) {
    return _client.get<LostPetData>(
      'lost-pets/$lostPetId',
      decoder: (json) => LostPetData.fromJson(json),
    );
  }

  Future<void> contactLostPetOwner(String lostPetId) async {
    await _client.postJson<Object?>(
      'lost-pets/$lostPetId/contact',
      decoder: (_) => null,
    );
  }

  /// Explicit, quota-limited reveal of the owner's contact (see docs/CONTACT_PRIVACY.md).
  Future<ContactRevealData> revealLostPetContact(String lostPetId) {
    return _client.postJson<ContactRevealData>(
      'lost-pets/$lostPetId/contact-reveal',
      decoder: (json) => ContactRevealData.fromJson(json),
    );
  }

  Future<ContactRevealData> revealAdoptionContact(String adoptionPostId) {
    return _client.postJson<ContactRevealData>(
      'adoption-posts/$adoptionPostId/contact-reveal',
      decoder: (json) => ContactRevealData.fromJson(json),
    );
  }

  Future<List<LostPetFollowUpData>> listDueLostPetFollowUps() {
    return _client.get<List<LostPetFollowUpData>>(
      'lost-pets/follow-ups/due',
      decoder: (json) => _readList(json)
          .map((item) => LostPetFollowUpData.fromJson(item))
          .toList(growable: false),
    );
  }

  Future<LostPetData> answerLostPetFollowUp(String followUpId,
      {required bool yes}) {
    return _client.postJson<LostPetData>(
      'lost-pets/follow-ups/$followUpId/answer',
      body: {'answer': yes ? 'yes' : 'no'},
      decoder: (json) => LostPetData.fromJson(json),
    );
  }

  Future<LostPetData> setLostPetResolution(String lostPetId,
      {required bool isResolved}) {
    return _client.patchJson<LostPetData>(
      'lost-pets/$lostPetId/resolution',
      body: {'is_resolved': isResolved},
      decoder: (json) => LostPetData.fromJson(json),
    );
  }

  Future<ApiPage<LostPetData>> listMyLostPets(
      {int limit = 50, String? cursor}) {
    return _client.get<ApiPage<LostPetData>>(
      'lost-pets/mine',
      queryParameters: {'limit': limit, if (cursor != null) 'cursor': cursor},
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => LostPetData.fromJson(item),
      ),
    );
  }

  Future<AdoptionPostData> getAdoptionPost(String adoptionPostId) {
    return _client.get<AdoptionPostData>(
      'adoption-posts/$adoptionPostId',
      decoder: (json) => AdoptionPostData.fromJson(json),
    );
  }

  Future<void> contactAdoptionOwner(String adoptionPostId) async {
    await _client.postJson<Object?>(
      'adoption-posts/$adoptionPostId/contact',
      decoder: (_) => null,
    );
  }

  Future<List<AdoptionFollowUpData>> listDueAdoptionFollowUps() {
    return _client.get<List<AdoptionFollowUpData>>(
      'adoption-posts/follow-ups/due',
      decoder: (json) => _readList(json)
          .map((item) => AdoptionFollowUpData.fromJson(item))
          .toList(growable: false),
    );
  }

  Future<AdoptionPostData> answerAdoptionFollowUp(String followUpId,
      {required bool yes}) {
    return _client.postJson<AdoptionPostData>(
      'adoption-posts/follow-ups/$followUpId/answer',
      body: {'answer': yes ? 'yes' : 'no'},
      decoder: (json) => AdoptionPostData.fromJson(json),
    );
  }

  Future<AdoptionPostData> setAdoptionResolution(String adoptionPostId,
      {required bool isResolved}) {
    return _client.patchJson<AdoptionPostData>(
      'adoption-posts/$adoptionPostId/resolution',
      body: {'is_resolved': isResolved},
      decoder: (json) => AdoptionPostData.fromJson(json),
    );
  }

  Future<ApiPage<AdoptionPostData>> listMyAdoptionPosts(
      {int limit = 50, String? cursor}) {
    return _client.get<ApiPage<AdoptionPostData>>(
      'adoption-posts/mine',
      queryParameters: {'limit': limit, if (cursor != null) 'cursor': cursor},
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => AdoptionPostData.fromJson(item),
      ),
    );
  }

  Future<ApiPage<FeedItem>> listLostPets({
    double? lat,
    double? lon,
    int? radiusMeters,
    int limit = 20,
    String? cursor,
    bool validForMap = false,
    String? bbox,
  }) {
    return _client.get<ApiPage<FeedItem>>(
      'lost-pets',
      queryParameters: <String, dynamic>{
        if (lat != null) 'lat': lat,
        if (lon != null) 'lon': lon,
        if (radiusMeters != null) 'radius_meters': radiusMeters,
        'limit': limit,
        if (validForMap) 'valid_for_map': true,
        if (bbox != null) 'bbox': bbox,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => LostPetData.fromJson(item),
      ),
    );
  }

  Future<ApiPage<LostPetMapData>> listMapLostPets({
    required String bbox,
    int limit = 100,
  }) {
    return _client.get<ApiPage<LostPetMapData>>(
      'lost-pets/map',
      queryParameters: <String, dynamic>{
        'bbox': bbox,
        'limit': limit,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => LostPetMapData.fromJson(item),
      ),
    );
  }

  Future<ApiPage<FeedItem>> listAdoptionPosts({
    int limit = 20,
    String? cursor,
  }) {
    return _client.get<ApiPage<FeedItem>>(
      'adoption-posts',
      queryParameters: <String, dynamic>{
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => AdoptionPostData.fromJson(item),
      ),
    );
  }

  Future<ApiPage<PostSummary>> listUserPosts(
    String userId, {
    int limit = 20,
    String? cursor,
    String sort = 'latest',
    bool includeViewerContext = true,
    String? kind,
  }) {
    return _client.get<ApiPage<PostSummary>>(
      'users/$userId/posts',
      authenticated: includeViewerContext,
      queryParameters: <String, dynamic>{
        'limit': limit,
        'sort': sort,
        if (cursor != null) 'cursor': cursor,
        if (kind != null) 'kind': kind,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => PostSummary.fromJson(item),
      ),
    );
  }

  Future<ApiPage<PostSummary>> listCatPosts(
    String catId, {
    int limit = 20,
    String? cursor,
    String sort = 'latest',
    bool includeViewerContext = true,
  }) {
    return _client.get<ApiPage<PostSummary>>(
      'cats/$catId/posts',
      authenticated: includeViewerContext,
      queryParameters: <String, dynamic>{
        'limit': limit,
        'sort': sort,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => PostSummary.fromJson(item),
      ),
    );
  }

  Future<List<LeaderboardEntryData>> listLeaderboard(
    String type, {
    String period = 'month',
    int limit = 20,
  }) {
    return _client.get<List<LeaderboardEntryData>>(
      'leaderboards/$type',
      authenticated: false,
      queryParameters: <String, dynamic>{
        'period': period,
        'limit': limit,
      },
      decoder: (json) {
        final list = _readList(json);
        return list.map(LeaderboardEntryData.fromJson).toList(growable: false);
      },
    );
  }

  Future<UserProfileData> getMe() {
    return _client.get<UserProfileData>(
      'users/me',
      decoder: (json) => UserProfileData.fromJson(json),
    );
  }

  Future<UserPublicData> getPublicProfile(String userId) {
    return _client.get<UserPublicData>(
      'users/$userId',
      decoder: (json) => UserPublicData.fromJson(json),
    );
  }

  /// Posts for a public profile preview. Signed-in viewers send their
  /// session ([includeViewerContext]) so like and saved state are their own,
  /// blocked authors stay hidden, and moderators see what they may see; the
  /// full list behind it (`/users/{id}/observations`) already does this.
  Future<ApiPage<PostSummary>> listPublicProfilePosts(
    String userId, {
    int limit = 20,
    String? cursor,
    String sort = 'latest',
    bool includeViewerContext = false,
  }) {
    return listUserPosts(
      userId,
      limit: limit,
      cursor: cursor,
      sort: sort,
      includeViewerContext: includeViewerContext,
    );
  }

  Future<ApiPage<CommentData>> listComments(
    String postId, {
    int limit = 20,
    String? cursor,
    String order = 'asc',
  }) {
    return _client.get<ApiPage<CommentData>>(
      'posts/$postId/comments',
      queryParameters: <String, dynamic>{
        'limit': limit,
        'order': order,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CommentData.fromJson(item),
      ),
    );
  }

  Future<ApiPage<CommentData>> listUserComments(
    String userId, {
    int limit = 20,
    String? cursor,
    String order = 'desc',
    bool includeViewerContext = true,
  }) {
    return _client.get<ApiPage<CommentData>>(
      'users/$userId/comments',
      authenticated: includeViewerContext,
      queryParameters: <String, dynamic>{
        'limit': limit,
        'order': order,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CommentData.fromJson(item),
      ),
    );
  }

  Future<CommentData> createComment(
    String postId,
    String content, {
    String? parentCommentId,
  }) {
    return _client.postJson<CommentData>(
      'posts/$postId/comments',
      body: <String, Object?>{
        'content': content,
        if (parentCommentId != null) 'parent_comment_id': parentCommentId,
      },
      decoder: (json) => CommentData.fromJson(json),
    );
  }

  Future<CommentData> updateComment(String commentId, String content) {
    return _client.patchJson<CommentData>(
      'comments/$commentId',
      body: <String, Object?>{'content': content},
      decoder: (json) => CommentData.fromJson(json),
    );
  }

  Future<void> deleteComment(String commentId) {
    return _client.delete('comments/$commentId');
  }

  Future<ApiPage<CommentData>> listLostPetComments(
    String lostPetId, {
    int limit = 20,
    String? cursor,
    String order = 'asc',
  }) {
    return _client.get<ApiPage<CommentData>>(
      'lost-pets/$lostPetId/comments',
      queryParameters: <String, dynamic>{
        'limit': limit,
        'order': order,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CommentData.fromJson(item),
      ),
    );
  }

  Future<CommentData> createLostPetComment(
    String lostPetId,
    String content, {
    String? parentCommentId,
  }) {
    return _client.postJson<CommentData>(
      'lost-pets/$lostPetId/comments',
      body: <String, Object?>{
        'content': content,
        if (parentCommentId != null) 'parent_comment_id': parentCommentId,
      },
      decoder: (json) => CommentData.fromJson(json),
    );
  }

  Future<ApiPage<CommentData>> listAdoptionPostComments(
    String adoptionPostId, {
    int limit = 20,
    String? cursor,
    String order = 'asc',
  }) {
    return _client.get<ApiPage<CommentData>>(
      'adoption-posts/$adoptionPostId/comments',
      queryParameters: <String, dynamic>{
        'limit': limit,
        'order': order,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CommentData.fromJson(item),
      ),
    );
  }

  Future<CommentData> createAdoptionPostComment(
    String adoptionPostId,
    String content, {
    String? parentCommentId,
  }) {
    return _client.postJson<CommentData>(
      'adoption-posts/$adoptionPostId/comments',
      body: <String, Object?>{
        'content': content,
        if (parentCommentId != null) 'parent_comment_id': parentCommentId,
      },
      decoder: (json) => CommentData.fromJson(json),
    );
  }

  // --- Forum (ADR-0026) -------------------------------------------------------

  Future<ForumMetaData> getForumMeta() {
    return _client.get<ForumMetaData>(
      'forum/meta',
      decoder: (json) => ForumMetaData.fromJson(json),
    );
  }

  /// [mine]: only the signed-in user's own topics (UX-01).
  Future<ApiPage<ForumTopicData>> listForumTopics({
    String? category,
    int limit = 20,
    String? cursor,
    bool mine = false,
    bool unanswered = false,
  }) {
    return _client.get<ApiPage<ForumTopicData>>(
      'forum/topics',
      queryParameters: <String, dynamic>{
        'limit': limit,
        if (category != null) 'category': category,
        if (mine) 'mine': true,
        if (unanswered) 'unanswered': true,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => ForumTopicData.fromJson(item),
      ),
    );
  }

  Future<ForumTopicData> getForumTopic(String topicId) {
    return _client.get<ForumTopicData>(
      'forum/topics/$topicId',
      decoder: (json) => ForumTopicData.fromJson(json),
    );
  }

  /// Creates a topic with 0-3 photos through the publication protocol
  /// ([publicationId] is the idempotency key, like the other create flows).
  Future<ForumTopicData> createForumTopic({
    required String publicationId,
    required String category,
    required String title,
    required String body,
    List<LostPetPhotoUpload> photos = const [],
  }) {
    final formData = FormData.fromMap(
      <String, dynamic>{
        'category': category,
        'title': title.trim(),
        'body': body.trim(),
        if (photos.isNotEmpty)
          'photos': photos
              .map(
                (photo) => MultipartFile.fromBytes(
                  photo.bytes,
                  filename: photo.filename,
                  contentType: MediaType.parse(photo.contentType),
                ),
              )
              .toList(growable: false),
      },
    );
    return _client.postMultipart<ForumTopicData>(
      'forum/topics',
      formData: formData,
      publicationId: publicationId,
      decoder: (json) => ForumTopicData.fromJson(json),
    );
  }

  Future<ForumTopicData> updateForumTopic(
    String topicId, {
    String? category,
    String? title,
    String? body,
  }) {
    return _client.patchJson<ForumTopicData>(
      'forum/topics/$topicId',
      body: <String, Object?>{
        if (category != null) 'category': category,
        if (title != null) 'title': title.trim(),
        if (body != null) 'body': body.trim(),
      },
      decoder: (json) => ForumTopicData.fromJson(json),
    );
  }

  /// [removalReason]: a moderator's category for the owner's notice (QA P9).
  Future<void> deleteForumTopic(String topicId, {String? removalReason}) {
    return _client.delete('forum/topics/$topicId',
        queryParameters: _removalQuery(removalReason));
  }

  /// Moderators only. Pinning twice or unpinning an unpinned topic is harmless.
  Future<void> setForumTopicPinned(String topicId, {required bool pinned}) {
    if (pinned) {
      return _client.postJson<Object?>(
        'forum/topics/$topicId/pin',
        body: const <String, Object?>{},
        decoder: (json) => json,
      );
    }
    return _client.delete('forum/topics/$topicId/pin');
  }

  Future<ApiPage<CommentData>> listForumTopicComments(
    String topicId, {
    int limit = 20,
    String? cursor,
    String order = 'asc',
  }) {
    return _client.get<ApiPage<CommentData>>(
      'forum/topics/$topicId/comments',
      queryParameters: <String, dynamic>{
        'limit': limit,
        'order': order,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => CommentData.fromJson(item),
      ),
    );
  }

  Future<CommentData> createForumTopicComment(
    String topicId,
    String content, {
    String? parentCommentId,
  }) {
    return _client.postJson<CommentData>(
      'forum/topics/$topicId/comments',
      body: <String, Object?>{
        'content': content,
        if (parentCommentId != null) 'parent_comment_id': parentCommentId,
      },
      decoder: (json) => CommentData.fromJson(json),
    );
  }

  Future<LikeData> likePost(String postId) {
    return _client.postJson<LikeData>(
      'posts/$postId/likes',
      body: const <String, Object?>{},
      decoder: (json) => LikeData.fromJson(json),
    );
  }

  Future<void> unlikePost(String postId) {
    return _client.delete('posts/$postId/likes');
  }

  /// Likes any [LikeTarget]; same contract as [likePost] (409 `ALREADY_LIKED` on a repeat).
  Future<LikeData> likeTarget(LikeTarget target, String id) {
    if (target == LikeTarget.post) return likePost(id);
    return _client.postJson<LikeData>(
      '${target.path(id)}/likes',
      body: const <String, Object?>{},
      decoder: (json) => LikeData.fromJson(json),
    );
  }

  /// Removes the viewer's like; idempotent like [unlikePost].
  Future<void> unlikeTarget(LikeTarget target, String id) {
    if (target == LikeTarget.post) return unlikePost(id);
    return _client.delete('${target.path(id)}/likes');
  }

  /// Adds another user's cat post to the viewer's saved posts (idempotent).
  Future<void> savePost(String postId) async {
    await _client.postJson<Object?>(
      'posts/$postId/saved',
      decoder: (json) => json,
    );
  }

  /// Removes a post from the viewer's saved posts (idempotent).
  Future<void> unsavePost(String postId) {
    return _client.delete('posts/$postId/saved');
  }

  /// The viewer's saved cat posts, most recently saved first.
  Future<ApiPage<PostSummary>> listSavedPosts({
    int limit = 20,
    String? cursor,
  }) {
    return _client.get<ApiPage<PostSummary>>(
      'users/me/saved-posts',
      queryParameters: <String, dynamic>{
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => PostSummary.fromJson(item),
      ),
    );
  }

  /// Records that a post page was opened; returns the post's view count.
  /// [collection] is the API path segment: `posts`, `lost-pets` or `adoption-posts`.
  Future<int> recordPostView(
    String collection,
    String id, {
    String? guestViewerId,
  }) {
    return _client.postJson<int>(
      '$collection/$id/views',
      body: const <String, Object?>{},
      headers: guestViewerId == null
          ? null
          : <String, String>{'X-Viewer-Id': guestViewerId},
      decoder: (json) => _readInt(_readMap(json)['view_count']),
    );
  }

  /// Feed cards the viewer saw; posts they may no longer see are left out of
  /// the result.
  Future<List<({String kind, String id, int viewCount})>> recordSeenPosts(
    List<({String kind, String id})> items, {
    String? guestViewerId,
  }) {
    return _client.postJson<List<({String kind, String id, int viewCount})>>(
      'views/seen',
      body: <String, Object?>{
        'items': [
          for (final item in items) {'kind': item.kind, 'id': item.id},
        ],
      },
      headers: guestViewerId == null
          ? null
          : <String, String>{'X-Viewer-Id': guestViewerId},
      decoder: (json) => [
        for (final raw in _readList(_readMap(json)['items']))
          (
            kind: _readString(_readMap(raw)['kind']),
            id: _readString(_readMap(raw)['id']),
            viewCount: _readInt(_readMap(raw)['view_count']),
          ),
      ],
    );
  }

  /// Whitelisted product events (ADR-0027). Signed in, the server attributes them to the
  /// account; otherwise to [installId].
  Future<void> sendAnalyticsEvents({
    required String installId,
    required List<Map<String, Object>> events,
  }) {
    return _client.postJson<void>(
      'analytics/events',
      body: <String, Object?>{'install_id': installId, 'events': events},
      decoder: (_) {},
    );
  }

  Future<ReportData> createReport({
    required String targetType,
    required String targetId,
    required String reason,
    Map<String, Object?>? metadata,
  }) {
    return _client.postJson<ReportData>(
      'reports',
      body: <String, Object?>{
        'target_type': targetType,
        'target_id': targetId,
        'reason': reason,
        if (metadata != null) 'metadata': metadata,
      },
      decoder: (json) => ReportData.fromJson(json),
    );
  }

  Future<ApiPage<ReportData>> listReports({
    String status = 'open',
    int limit = 20,
    String? cursor,
  }) {
    return _client.get<ApiPage<ReportData>>(
      'moderation/reports',
      queryParameters: <String, dynamic>{
        'status': status,
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(
        json,
        (item) => ReportData.fromJson(item),
      ),
    );
  }

  Future<ReportData> getReport(String reportId) {
    return _client.get<ReportData>(
      'moderation/reports/$reportId',
      decoder: (json) => ReportData.fromJson(json),
    );
  }

  Future<ReportData> handleReport({
    required String reportId,
    required String status,
    String? action,
    String? note,
    String? removalReason,
  }) {
    return _client.patchJson<ReportData>(
      'moderation/reports/$reportId',
      body: <String, Object?>{
        'status': status,
        if (action != null) 'action': action,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        if (removalReason != null) 'removal_reason': removalReason,
      },
      decoder: (json) => ReportData.fromJson(json),
    );
  }

  Future<void> deleteModerationPost(String postId, {String? removalReason}) {
    return _client.delete('moderation/posts/$postId',
        queryParameters: _removalQuery(removalReason));
  }

  /// Lifts a moderator suspension (SEC-06); the user's content becomes visible again.
  Future<void> unsuspendUser(String userId) {
    return _client.postJson<Object?>(
      'moderation/users/${Uri.encodeComponent(userId)}/unsuspend',
      body: const <String, Object?>{},
      decoder: (_) => null,
    );
  }

  Future<List<PostHistoryEntry>> getPostHistory(String postId) {
    return _client.get<List<PostHistoryEntry>>(
      'moderation/posts/$postId/history',
      decoder: (json) => _readList(json)
          .map(PostHistoryEntry.fromJson)
          .toList(growable: false),
    );
  }

  Future<UserProfileData> updateMe({
    String? name,
    String? bio,
    String? phoneNumber,
    String? telegramUsername,
    String? preferredLanguage,
    bool? allowPublicActivityView,
    String? avatarUrl,
  }) {
    return _client.patchJson<UserProfileData>(
      'users/me',
      body: <String, Object?>{
        if (name != null) 'name': name,
        if (bio != null) 'bio': bio,
        if (phoneNumber != null) 'phone_number': phoneNumber,
        if (telegramUsername != null) 'telegram_username': telegramUsername,
        if (preferredLanguage != null) 'preferred_language': preferredLanguage,
        if (allowPublicActivityView != null)
          'allow_public_activity_view': allowPublicActivityView,
        if (avatarUrl != null) 'avatar_url': avatarUrl,
      },
      decoder: (json) => UserProfileData.fromJson(json),
    );
  }

  Future<void> deleteMe() {
    return _client.delete('users/me');
  }

  /// Sends product feedback. [category] is `bug`, `suggestion` or `other`;
  /// [platform] is `web` or `android`.
  Future<void> submitFeedback({
    required String category,
    required String message,
    String? platform,
    String? appVersion,
  }) {
    return _client.postJson<Object?>(
      'feedback',
      body: <String, Object?>{
        'category': category,
        'message': message,
        if (platform != null) 'platform': platform,
        if (appVersion != null && appVersion.isNotEmpty)
          'app_version': appVersion,
      },
      decoder: (_) => null,
    );
  }

  Future<void> blockUser(String userId) {
    return _client.postJson<Object?>(
      'users/$userId/block',
      body: const <String, Object?>{},
      decoder: (_) => null,
    );
  }

  Future<void> unblockUser(String userId) {
    return _client.delete('users/$userId/block');
  }

  /// Sends a friend request, or accepts theirs when they already asked
  /// (docs/FRIENDS.md). Repeating it changes nothing.
  Future<FriendshipStateData> sendFriendRequest(String userId) {
    return _client.postJson<FriendshipStateData>(
      'users/$userId/friend-request',
      body: const <String, Object?>{},
      decoder: (json) => FriendshipStateData.fromJson(json),
    );
  }

  /// Withdraws the signed-in user's pending request. Idempotent.
  Future<void> cancelFriendRequest(String userId) {
    return _client.delete('users/$userId/friend-request');
  }

  Future<FriendshipStateData> acceptFriendRequest(String userId) {
    return _client.postJson<FriendshipStateData>(
      'users/$userId/friend-request/accept',
      body: const <String, Object?>{},
      decoder: (json) => FriendshipStateData.fromJson(json),
    );
  }

  /// Declines silently: the sender is not told.
  Future<FriendshipStateData> declineFriendRequest(String userId) {
    return _client.postJson<FriendshipStateData>(
      'users/$userId/friend-request/decline',
      body: const <String, Object?>{},
      decoder: (json) => FriendshipStateData.fromJson(json),
    );
  }

  /// Ends a friendship. Idempotent.
  Future<void> removeFriend(String userId) {
    return _client.delete('users/$userId/friend');
  }

  /// The signed-in user's friends, newest first. Private to them.
  Future<ApiPage<FriendData>> listFriends({int limit = 50, String? cursor}) {
    return _client.get<ApiPage<FriendData>>(
      'users/me/friends',
      queryParameters: <String, dynamic>{
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(json, FriendData.fromJson),
    );
  }

  /// Pending requests to ([incoming]) or from the signed-in user.
  Future<ApiPage<FriendRequestData>> listFriendRequests({
    bool incoming = true,
    int limit = 50,
    String? cursor,
  }) {
    return _client.get<ApiPage<FriendRequestData>>(
      'users/me/friend-requests',
      queryParameters: <String, dynamic>{
        'direction': incoming ? 'incoming' : 'outgoing',
        'limit': limit,
        if (cursor != null) 'cursor': cursor,
      },
      decoder: (json) => ApiPage.fromJson(json, FriendRequestData.fromJson),
    );
  }

  Future<List<BlockedUserData>> listBlockedUsers() {
    return _client.get<List<BlockedUserData>>(
      'users/me/blocks',
      decoder: (json) {
        final items = _readMap(json)['items'];
        if (items is! List) return const <BlockedUserData>[];
        return items.map(BlockedUserData.fromJson).toList(growable: false);
      },
    );
  }

  Future<UserProfileData> updateAvatar({
    required Uint8List avatarBytes,
    required String avatarFilename,
    required String avatarContentType,
  }) {
    final formData = FormData.fromMap(
      <String, dynamic>{
        'avatar': MultipartFile.fromBytes(
          avatarBytes,
          filename: avatarFilename,
          contentType: MediaType.parse(avatarContentType),
        ),
      },
    );
    return _client.postMultipart<UserProfileData>(
      'users/me/avatar',
      formData: formData,
      decoder: (json) => UserProfileData.fromJson(json),
    );
  }

  /// Removes the profile photo; the profile then shows initials.
  Future<void> deleteAvatar() {
    return _client.delete('users/me/avatar');
  }

  Future<PostDetail> createObservation({
    required String publicationId,
    required List<ObservationPhotoUpload> photos,
    GeoPoint? location,
    String kind = 'observation',
    String? catName,
    String? description,
    bool isPublic = true,
  }) {
    final formData = FormData.fromMap(
      <String, dynamic>{
        'photos': photos
            .map(
              (photo) => MultipartFile.fromBytes(
                photo.bytes,
                filename: photo.filename,
                contentType: MediaType.parse(photo.contentType),
              ),
            )
            .toList(growable: false),
        if (location != null) 'location': jsonEncode(location.toJson()),
        if (catName != null && catName.trim().isNotEmpty)
          'new_cat': jsonEncode(<String, String>{'name': catName.trim()}),
        'kind': kind,
        'is_public': isPublic,
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
      },
    );

    return _client.postMultipart<PostDetail>(
      'posts',
      formData: formData,
      publicationId: publicationId,
      decoder: (json) => PostDetail.fromJson(json),
    );
  }

  Future<PostDetail> updateObservation({
    required String postId,
    required String? description,
    required GeoPoint? location,
    required bool isPublic,
    String? kind,
    String? status,
    List<ObservationPhotoUpload>? replacementPhotos,
  }) {
    final body = <String, Object?>{
      'description':
          description?.trim().isEmpty == true ? null : description?.trim(),
      'location': location?.toJson(),
      'is_public': isPublic,
      if (kind != null) 'kind': kind,
      if (status != null) 'status': status,
    };
    if (replacementPhotos == null) {
      return _client.patchJson<PostDetail>(
        'posts/$postId',
        body: body,
        decoder: (json) => PostDetail.fromJson(json),
      );
    }
    final formData = FormData.fromMap(
      <String, dynamic>{
        'description': description?.trim() ?? '',
        'location': jsonEncode(location?.toJson()),
        'is_public': isPublic,
        if (kind != null) 'kind': kind,
        if (status != null) 'status': status,
        'photos': replacementPhotos
            .map(
              (photo) => MultipartFile.fromBytes(
                photo.bytes,
                filename: photo.filename,
                contentType: MediaType.parse(photo.contentType),
              ),
            )
            .toList(growable: false),
      },
    );
    return _client.patchMultipart<PostDetail>(
      'posts/$postId',
      formData: formData,
      decoder: (json) => PostDetail.fromJson(json),
    );
  }

  Future<void> deleteObservation(String postId) {
    return _client.delete('posts/$postId');
  }

  Future<LostPetData> createLostPet({
    required String publicationId,
    required List<LostPetPhotoUpload> photos,
    required GeoPoint lastSeenLocation,
    required String petName,
    String? additionalInfo,
  }) {
    final formData = FormData.fromMap(
      <String, dynamic>{
        'last_seen_location': jsonEncode(lastSeenLocation.toJson()),
        'pet_name': petName.trim(),
        // No consent field: the profile phone is the consent
        // (docs/CONTACT_PRIVACY.md).
        if (additionalInfo != null && additionalInfo.trim().isNotEmpty)
          'additional_info': additionalInfo.trim(),
        'photos': photos
            .map(
              (photo) => MultipartFile.fromBytes(
                photo.bytes,
                filename: photo.filename,
                contentType: MediaType.parse(photo.contentType),
              ),
            )
            .toList(growable: false),
      },
    );

    return _client.postMultipart<LostPetData>(
      'lost-pets',
      formData: formData,
      publicationId: publicationId,
      decoder: (json) => LostPetData.fromJson(json),
    );
  }

  Future<LostPetData> updateLostPet({
    required String lostPetId,
    required String petName,
    required String phoneNumber,
    required String? telegramUsername,
    required GeoPoint lastSeenLocation,
    required String? additionalInfo,
    List<LostPetPhotoUpload>? replacementPhotos,
  }) {
    final trimmedTelegram = telegramUsername?.trim();
    final normalizedTelegram =
        trimmedTelegram != null && trimmedTelegram.startsWith('@')
            ? trimmedTelegram.substring(1)
            : trimmedTelegram;
    final fields = <String, Object?>{
      'pet_name': petName.trim(),
      'owner_phone_number': phoneNumber.trim(),
      'owner_telegram_username':
          normalizedTelegram?.isEmpty == true ? null : normalizedTelegram,
      'last_seen_location': lastSeenLocation.toJson(),
      'additional_info': additionalInfo?.trim().isEmpty == true
          ? null
          : additionalInfo?.trim(),
    };
    if (replacementPhotos == null) {
      return _client.patchJson<LostPetData>(
        'lost-pets/$lostPetId',
        body: fields,
        decoder: (json) => LostPetData.fromJson(json),
      );
    }
    final formData = FormData.fromMap(<String, dynamic>{
      ...fields,
      'owner_telegram_username': normalizedTelegram ?? '',
      'additional_info': additionalInfo?.trim() ?? '',
      'last_seen_location': jsonEncode(lastSeenLocation.toJson()),
      'photos': replacementPhotos
          .map(
            (photo) => MultipartFile.fromBytes(
              photo.bytes,
              filename: photo.filename,
              contentType: MediaType.parse(photo.contentType),
            ),
          )
          .toList(growable: false),
    });
    return _client.patchMultipart<LostPetData>(
      'lost-pets/$lostPetId',
      formData: formData,
      decoder: (json) => LostPetData.fromJson(json),
    );
  }

  Future<void> deleteLostPet(String lostPetId, {String? removalReason}) {
    return _client.delete('lost-pets/$lostPetId',
        queryParameters: _removalQuery(removalReason));
  }

  Future<AdoptionPostData> createAdoptionPost({
    required String publicationId,
    required List<LostPetPhotoUpload> photos,
    required String petName,
    String? additionalInfo,
  }) {
    final formData = FormData.fromMap(
      <String, dynamic>{
        'pet_name': petName.trim(),
        if (additionalInfo != null && additionalInfo.trim().isNotEmpty)
          'additional_info': additionalInfo.trim(),
        'photos': photos
            .map(
              (photo) => MultipartFile.fromBytes(
                photo.bytes,
                filename: photo.filename,
                contentType: MediaType.parse(photo.contentType),
              ),
            )
            .toList(growable: false),
      },
    );

    return _client.postMultipart<AdoptionPostData>(
      'adoption-posts',
      formData: formData,
      publicationId: publicationId,
      decoder: (json) => AdoptionPostData.fromJson(json),
    );
  }

  Future<AdoptionPostData> updateAdoptionPost({
    required String adoptionPostId,
    required String petName,
    required String phoneNumber,
    required String telegramUsername,
    required String additionalInfo,
    List<LostPetPhotoUpload>? replacementPhotos,
  }) {
    final fields = <String, dynamic>{
      'pet_name': petName.trim(),
      'owner_phone_number': phoneNumber.trim(),
      'owner_telegram_username': telegramUsername.trim(),
      'additional_info': additionalInfo.trim(),
    };
    if (replacementPhotos != null) {
      fields['photos'] = replacementPhotos
          .map((photo) => MultipartFile.fromBytes(
                photo.bytes,
                filename: photo.filename,
                contentType: MediaType.parse(photo.contentType),
              ))
          .toList(growable: false);
    }
    return _client.patchMultipart<AdoptionPostData>(
      'adoption-posts/$adoptionPostId',
      formData: FormData.fromMap(fields),
      decoder: (json) => AdoptionPostData.fromJson(json),
    );
  }

  Future<void> deleteAdoptionPost(String adoptionPostId,
      {String? removalReason}) {
    return _client.delete('adoption-posts/$adoptionPostId',
        queryParameters: _removalQuery(removalReason));
  }

  static Map<String, dynamic>? _removalQuery(String? removalReason) =>
      removalReason == null ? null : {'removal_reason': removalReason};
}

class LostPetPhotoUpload {
  const LostPetPhotoUpload({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final Uint8List bytes;
  final String filename;
  final String contentType;
}

class ObservationPhotoUpload {
  const ObservationPhotoUpload({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final Uint8List bytes;
  final String filename;
  final String contentType;
}

class ApiPage<T> {
  const ApiPage({
    required this.items,
    required this.limit,
    this.nextCursor,
  });

  final List<T> items;
  final String? nextCursor;
  final int limit;

  factory ApiPage.fromJson(
    Object? json,
    T Function(Object? json) itemFromJson,
  ) {
    final map = _readMap(json);
    final items =
        _readList(map['items']).map(itemFromJson).toList(growable: false);
    return ApiPage<T>(
      items: items,
      nextCursor: _readStringOrNull(map['next_cursor']),
      limit: _readInt(map['limit'], fallback: items.length),
    );
  }
}

class GeoPoint {
  const GeoPoint({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  factory GeoPoint.fromJson(Object? json) {
    final map = _readMap(json);
    return GeoPoint(
      latitude: _readDouble(map['latitude']),
      longitude: _readDouble(map['longitude']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'latitude': latitude,
        'longitude': longitude,
      };
}

class CatSummary {
  const CatSummary({
    required this.id,
    required this.status,
    required this.totalObservations,
    this.name,
    this.coverPhotoUrl,
    this.canonicalLocation,
    this.lastSeenAt,
    this.latestPostKind,
    this.distanceMeters,
    this.previewThumbUrl,
  });

  final String id;
  final String? name;
  final String status;
  final String? coverPhotoUrl;

  /// Thumbnail of the first photo of the cat's latest post the viewer may
  /// see: the map pin picture. Null when that photo has no thumbnail.
  final String? previewThumbUrl;
  final GeoPoint? canonicalLocation;
  final DateTime? lastSeenAt;
  final String? latestPostKind;
  final int totalObservations;
  final double? distanceMeters;

  factory CatSummary.fromJson(Object? json) {
    final map = _readMap(json);
    return CatSummary(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      status: _readString(map['status']),
      coverPhotoUrl: _readStringOrNull(map['cover_photo_url']),
      canonicalLocation: _readNullableGeoPoint(map['canonical_location']),
      lastSeenAt: _readDateTimeOrNull(map['last_seen_at']),
      latestPostKind: _readStringOrNull(map['latest_post_kind']),
      totalObservations: _readInt(map['total_observations']),
      distanceMeters: _readDoubleOrNull(map['distance_meters']),
      previewThumbUrl: _readStringOrNull(map['preview_thumb_url']),
    );
  }
}

class PlaceSummary {
  const PlaceSummary({
    required this.id,
    required this.name,
    required this.category,
    required this.categories,
    required this.location,
    required this.source,
    this.address,
    this.phone,
    this.phone2,
    this.instagram,
    this.telegram,
    this.website,
    this.openingHours,
    this.daysOff,
    this.description,
    this.sourceId,
    this.verifiedAt,
    this.distanceMeters,
  });

  final String id;
  final String name;
  final String category;
  final List<String> categories;
  final GeoPoint location;
  final String? address;
  final String? phone;
  final String? phone2;
  final String? instagram;
  final String? telegram;
  final String? website;
  final String? openingHours;
  final String? daysOff;
  final String? description;
  final String source;
  final String? sourceId;
  final DateTime? verifiedAt;
  final double? distanceMeters;

  factory PlaceSummary.fromJson(Object? json) {
    final map = _readMap(json);
    final primaryCategory = _readString(map['category']);
    final categories = _readListOrEmpty(map['categories'])
        .map(_readString)
        .toList(growable: false);
    return PlaceSummary(
      id: _readString(map['id']),
      name: _readString(map['name']),
      category: primaryCategory,
      categories: categories.isEmpty ? <String>[primaryCategory] : categories,
      location: GeoPoint.fromJson(map['location']),
      address: _readStringOrNull(map['address']),
      phone: _readStringOrNull(map['phone']),
      phone2: _readStringOrNull(map['phone_2']),
      instagram: _readStringOrNull(map['instagram']),
      telegram: _readStringOrNull(map['telegram']),
      website: _readStringOrNull(map['website']),
      openingHours: _readStringOrNull(map['opening_hours']),
      daysOff: _readStringOrNull(map['days_off']),
      description: _readStringOrNull(map['description']),
      source: _readString(map['source']),
      sourceId: _readStringOrNull(map['source_id']),
      verifiedAt: _readDateTimeOrNull(map['verified_at']),
      distanceMeters: _readDoubleOrNull(map['distance_meters']),
    );
  }
}

class PostAuthorData {
  const PostAuthorData({
    this.id,
    this.name,
    this.avatarUrl,
  });

  final String? id;
  final String? name;
  final String? avatarUrl;

  factory PostAuthorData.fromJson(Object? json) {
    final map = _readMap(json);
    return PostAuthorData(
      id: _readStringOrNull(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
    );
  }
}

class PostCatData {
  const PostCatData({
    required this.id,
    required this.status,
    this.name,
    this.coverPhotoUrl,
  });

  final String id;
  final String? name;
  final String status;
  final String? coverPhotoUrl;

  factory PostCatData.fromJson(Object? json) {
    final map = _readMap(json);
    return PostCatData(
      id: _readString(map['id']),
      status: _readStringOrNull(map['status']) ?? 'unknown',
      name: _readStringOrNull(map['name']),
      coverPhotoUrl: _readStringOrNull(map['cover_photo_url']),
    );
  }
}

sealed class FeedItem {
  const FeedItem();

  String get id;
  DateTime get createdAt;
  String get itemType;

  factory FeedItem.fromJson(Object? json) {
    final map = _readMap(json);
    final itemType = _readStringOrNull(map['item_type']) ?? 'observation';
    if (itemType == 'lost_pet') {
      return LostPetData.fromJson(map);
    }
    if (itemType == 'adoption') {
      return AdoptionPostData.fromJson(map);
    }
    return PostSummary.fromJson(map);
  }
}

class PostSummary extends FeedItem {
  const PostSummary({
    required this.id,
    required this.cat,
    required this.photoUrl,
    required this.photoUrls,
    required this.location,
    required this.createdAt,
    required this.likeCount,
    required this.commentCount,
    required this.isLikedByMe,
    this.isSavedByMe = false,
    this.viewCount = 0,
    this.kind = 'observation',
    this.author,
    this.thumbUrl,
    this.description,
    this.status,
  }) : super();

  @override
  final String id;
  @override
  String get itemType => 'observation';
  final PostCatData cat;
  final PostAuthorData? author;
  final String photoUrl;
  final List<String> photoUrls;
  final String? thumbUrl;
  final String? description;
  final String? status;
  final GeoPoint? location;
  @override
  final DateTime createdAt;
  final int likeCount;
  final int commentCount;
  final int viewCount;
  final bool isLikedByMe;

  /// Whether the signed-in viewer saved this post (see `savePost`).
  final bool isSavedByMe;
  final String kind;

  factory PostSummary.fromJson(Object? json) {
    final map = _readMap(json);
    final photoUrl = _readString(map['photo_url']);
    final photoUrls = _readListOrEmpty(map['photo_urls'])
        .whereType<String>()
        .where((url) => url.isNotEmpty)
        .toList(growable: false);
    return PostSummary(
      id: _readString(map['id']),
      cat: PostCatData.fromJson(map['cat']),
      author:
          map['author'] == null ? null : PostAuthorData.fromJson(map['author']),
      photoUrl: photoUrl,
      photoUrls: photoUrls.isEmpty ? [photoUrl] : photoUrls,
      thumbUrl: _readStringOrNull(map['thumb_url']),
      description: _readStringOrNull(map['description']),
      kind: _readStringOrNull(map['kind']) ?? 'observation',
      status: _readStringOrNull(map['status']),
      location: _readNullableGeoPoint(map['location']),
      createdAt: _readDateTime(map['created_at']),
      likeCount: _readInt(map['like_count']),
      commentCount: _readInt(map['comment_count']),
      viewCount: _readInt(map['view_count']),
      isLikedByMe: _readBool(map['is_liked_by_me']),
      isSavedByMe: _readBoolOrNull(map['is_saved_by_me']) ?? false,
    );
  }
}

class PostDetail extends PostSummary {
  const PostDetail({
    required super.id,
    required super.cat,
    required super.photoUrl,
    required super.photoUrls,
    required super.location,
    required super.createdAt,
    required super.likeCount,
    required super.commentCount,
    required super.isLikedByMe,
    super.isSavedByMe,
    super.viewCount,
    this.updatedAt,
    this.isPublic = true,
    this.isEdited = false,
    super.author,
    super.thumbUrl,
    super.description,
    super.kind,
    super.status,
  });

  final DateTime? updatedAt;
  final bool isPublic;
  final bool isEdited;

  factory PostDetail.fromJson(Object? json) {
    final map = _readMap(json);
    final summary = PostSummary.fromJson(map);
    return PostDetail(
      id: summary.id,
      cat: summary.cat,
      author: summary.author,
      photoUrl: summary.photoUrl,
      photoUrls: summary.photoUrls,
      thumbUrl: summary.thumbUrl,
      description: summary.description,
      kind: summary.kind,
      status: summary.status,
      location: summary.location,
      createdAt: summary.createdAt,
      likeCount: summary.likeCount,
      commentCount: summary.commentCount,
      viewCount: summary.viewCount,
      isLikedByMe: summary.isLikedByMe,
      isSavedByMe: summary.isSavedByMe,
      updatedAt: map['updated_at'] == null
          ? summary.createdAt
          : _readDateTime(map['updated_at']),
      isPublic: _readBoolOrNull(map['is_public']) ?? true,
      isEdited: _readBoolOrNull(map['is_edited']) ?? false,
    );
  }
}

class PostHistoryEntry {
  const PostHistoryEntry({
    required this.id,
    required this.postId,
    required this.action,
    required this.before,
    required this.after,
    required this.createdAt,
    this.actorId,
    this.actorName,
  });

  final String id;
  final String postId;
  final String action;
  final Map<String, Object?> before;
  final Map<String, Object?> after;
  final DateTime createdAt;
  final String? actorId;
  final String? actorName;

  factory PostHistoryEntry.fromJson(Object? json) {
    final map = _readMap(json);
    return PostHistoryEntry(
      id: _readString(map['id']),
      postId: _readString(map['post_id']),
      action: _readString(map['action']),
      before: _readMap(map['before']),
      after: _readMap(map['after']),
      createdAt: _readDateTime(map['created_at']),
      actorId: _readStringOrNull(map['actor_id']),
      actorName: _readStringOrNull(map['actor_name']),
    );
  }
}

class LostPetFollowUpData {
  const LostPetFollowUpData({
    required this.id,
    required this.lostPetId,
    required this.petName,
    required this.dueAt,
  });

  final String id;
  final String lostPetId;
  final String petName;
  final DateTime dueAt;

  factory LostPetFollowUpData.fromJson(Object? json) {
    final map = _readMap(json);
    return LostPetFollowUpData(
      id: _readString(map['id']),
      lostPetId: _readString(map['lost_pet_id']),
      petName: _readString(map['pet_name']),
      dueAt: _readDateTime(map['due_at']),
    );
  }
}

class ContactRevealData {
  const ContactRevealData({required this.phoneNumber, this.telegramUsername});

  final String phoneNumber;
  final String? telegramUsername;

  factory ContactRevealData.fromJson(Object? json) {
    final map = _readMap(json);
    return ContactRevealData(
      phoneNumber: _readString(map['phone_number']),
      telegramUsername: _readStringOrNull(map['telegram_username']),
    );
  }
}

class LostPetData extends FeedItem {
  const LostPetData({
    required this.id,
    required this.petName,
    required this.ownerPhoneNumber,
    this.ownerTelegramUsername,
    this.contactAvailable = false,
    required this.photoUrl,
    required this.photoUrls,
    required this.lastSeenLocation,
    required this.createdAt,
    required this.isResolved,
    required this.commentCount,
    this.viewCount = 0,
    this.likeCount = 0,
    this.isLikedByMe = false,
    this.author,
    this.thumbUrl,
    this.additionalInfo,
  }) : super();

  @override
  final String id;
  @override
  String get itemType => 'lost_pet';
  final PostAuthorData? author;
  final String petName;
  final String? ownerPhoneNumber;
  final String? ownerTelegramUsername;

  /// The owner can be contacted. Phone and Telegram are only sent to signed-in viewers on the
  /// detail endpoint, so guests rely on this flag to see the "Contact owner" action.
  final bool contactAvailable;
  final String photoUrl;
  final String? thumbUrl;
  final List<String> photoUrls;
  final GeoPoint? lastSeenLocation;
  final String? additionalInfo;
  final bool isResolved;
  final int commentCount;
  final int viewCount;
  final int likeCount;
  final bool isLikedByMe;
  @override
  final DateTime createdAt;

  factory LostPetData.fromJson(Object? json) {
    final map = _readMap(json);
    final photoUrls = _readList(map['photo_urls'])
        .whereType<String>()
        .where((url) => url.isNotEmpty)
        .toList(growable: false);
    final photoUrl = _readString(map['photo_url']);
    return LostPetData(
      id: _readString(map['id']),
      petName: _readString(map['pet_name']),
      author:
          map['author'] == null ? null : PostAuthorData.fromJson(map['author']),
      ownerPhoneNumber: _readStringOrNull(map['owner_phone_number']),
      ownerTelegramUsername: _readStringOrNull(map['owner_telegram_username']),
      contactAvailable: _readBoolOrNull(map['contact_available']) ??
          _readStringOrNull(map['owner_phone_number']) != null,
      photoUrl: photoUrl,
      thumbUrl: _readStringOrNull(map['thumb_url']),
      photoUrls: photoUrls.isEmpty ? [photoUrl] : photoUrls,
      lastSeenLocation: map['last_seen_location'] == null
          ? null
          : GeoPoint.fromJson(map['last_seen_location']),
      additionalInfo: _readStringOrNull(map['additional_info']),
      isResolved: _readBool(map['is_resolved']),
      commentCount: _readInt(map['comment_count']),
      viewCount: _readInt(map['view_count']),
      likeCount: _readInt(map['like_count']),
      isLikedByMe: _readBoolOrNull(map['is_liked_by_me']) ?? false,
      createdAt: _readDateTime(map['created_at']),
    );
  }
}

class LostPetMapData extends FeedItem {
  const LostPetMapData({
    required this.id,
    required this.petName,
    required this.lastSeenLocation,
    required this.createdAt,
    this.isResolved = false,
    this.thumbUrl,
  }) : super();

  @override
  final String id;
  @override
  String get itemType => 'lost_pet';
  final String petName;
  final GeoPoint lastSeenLocation;
  final bool isResolved;

  /// Thumbnail of the announcement's first photo, for the map pin.
  final String? thumbUrl;
  @override
  final DateTime createdAt;

  factory LostPetMapData.fromJson(Object? json) {
    final map = _readMap(json);
    return LostPetMapData(
      id: _readString(map['id']),
      petName: _readString(map['pet_name']),
      lastSeenLocation: GeoPoint.fromJson(map['last_seen_location']),
      isResolved: _readBoolOrNull(map['is_resolved']) ?? false,
      createdAt: _readDateTime(map['created_at']),
      thumbUrl: _readStringOrNull(map['thumb_url']),
    );
  }
}

class AdoptionFollowUpData {
  const AdoptionFollowUpData({
    required this.id,
    required this.adoptionPostId,
    required this.petName,
    required this.dueAt,
  });

  final String id;
  final String adoptionPostId;
  final String petName;
  final DateTime dueAt;

  factory AdoptionFollowUpData.fromJson(Object? json) {
    final map = _readMap(json);
    return AdoptionFollowUpData(
      id: _readString(map['id']),
      adoptionPostId: _readString(map['adoption_post_id']),
      petName: _readString(map['pet_name']),
      dueAt: _readDateTime(map['due_at']),
    );
  }
}

class AdoptionPostData extends FeedItem {
  const AdoptionPostData({
    required this.id,
    required this.petName,
    required this.ownerPhoneNumber,
    this.ownerTelegramUsername,
    this.contactAvailable = false,
    required this.photoUrl,
    required this.photoUrls,
    required this.createdAt,
    required this.commentCount,
    this.viewCount = 0,
    this.likeCount = 0,
    this.isLikedByMe = false,
    this.author,
    this.thumbUrl,
    this.additionalInfo,
    this.isResolved = false,
  }) : super();

  @override
  final String id;
  @override
  String get itemType => 'adoption';
  final PostAuthorData? author;
  final String petName;
  final String? ownerPhoneNumber;
  final String? ownerTelegramUsername;

  /// See [LostPetData.contactAvailable].
  final bool contactAvailable;
  final String photoUrl;
  final String? thumbUrl;
  final List<String> photoUrls;
  final String? additionalInfo;
  final bool isResolved;
  final int commentCount;
  final int viewCount;
  final int likeCount;
  final bool isLikedByMe;
  @override
  final DateTime createdAt;

  factory AdoptionPostData.fromJson(Object? json) {
    final map = _readMap(json);
    final photoUrls = _readList(map['photo_urls'])
        .whereType<String>()
        .where((url) => url.isNotEmpty)
        .toList(growable: false);
    final photoUrl = _readString(map['photo_url']);
    return AdoptionPostData(
      id: _readString(map['id']),
      petName: _readString(map['pet_name']),
      author:
          map['author'] == null ? null : PostAuthorData.fromJson(map['author']),
      ownerPhoneNumber: _readStringOrNull(map['owner_phone_number']),
      ownerTelegramUsername: _readStringOrNull(map['owner_telegram_username']),
      contactAvailable: _readBoolOrNull(map['contact_available']) ??
          _readStringOrNull(map['owner_phone_number']) != null,
      photoUrl: photoUrl,
      thumbUrl: _readStringOrNull(map['thumb_url']),
      photoUrls: photoUrls.isEmpty ? [photoUrl] : photoUrls,
      additionalInfo: _readStringOrNull(map['additional_info']),
      isResolved: map['is_resolved'] == true,
      commentCount: _readInt(map['comment_count']),
      viewCount: _readInt(map['view_count']),
      likeCount: _readInt(map['like_count']),
      isLikedByMe: _readBoolOrNull(map['is_liked_by_me']) ?? false,
      createdAt: _readDateTime(map['created_at']),
    );
  }
}

class UserProfileData {
  const UserProfileData({
    required this.id,
    required this.email,
    required this.registeredAt,
    required this.observationCount,
    required this.totalLikesReceived,
    required this.commentCount,
    this.name,
    this.avatarUrl,
    this.phoneNumber,
    this.telegramUsername,
    this.preferredLanguage = 'en',
    this.allowPublicActivityView = true,
    this.bio,
    this.isModerator = false,
    this.friendCount = 0,
  });

  final String id;
  final String email;
  final String? name;
  final String? avatarUrl;
  final String? phoneNumber;
  final String? telegramUsername;
  final String preferredLanguage;
  final bool allowPublicActivityView;
  final String? bio;
  final DateTime registeredAt;
  final int observationCount;
  final int totalLikesReceived;
  final int commentCount;
  final bool isModerator;

  /// Active friends of the signed-in user (docs/FRIENDS.md).
  final int friendCount;

  factory UserProfileData.fromJson(Object? json) {
    final map = _readMap(json);
    return UserProfileData(
      id: _readString(map['id']),
      email: _readString(map['email']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
      phoneNumber: _readStringOrNull(map['phone_number']),
      telegramUsername: _readStringOrNull(map['telegram_username']),
      preferredLanguage: _readStringOrNull(map['preferred_language']) ?? 'en',
      allowPublicActivityView:
          _readBoolOrNull(map['allow_public_activity_view']) ?? true,
      bio: _readStringOrNull(map['bio']),
      registeredAt: _readDateTime(map['registered_at']),
      observationCount: _readInt(map['observation_count']),
      totalLikesReceived: _readInt(map['total_likes_received']),
      commentCount: _readInt(map['comment_count']),
      isModerator: _readBoolOrNull(map['is_moderator']) ?? false,
      friendCount: _readInt(map['friend_count']),
    );
  }
}

/// The signed-in viewer's relation to another user (docs/FRIENDS.md).
enum FriendshipStatus {
  none,
  requestSent,
  requestReceived,
  friends;

  static FriendshipStatus? fromJson(Object? value) => switch (value) {
        'none' => FriendshipStatus.none,
        'request_sent' => FriendshipStatus.requestSent,
        'request_received' => FriendshipStatus.requestReceived,
        'friends' => FriendshipStatus.friends,
        _ => null,
      };
}

/// What a friend action returns: the new relation and the other user's
/// friend count.
class FriendshipStateData {
  const FriendshipStateData({required this.status, required this.friendCount});

  final FriendshipStatus status;
  final int friendCount;

  factory FriendshipStateData.fromJson(Object? json) {
    final map = _readMap(json);
    return FriendshipStateData(
      status: FriendshipStatus.fromJson(map['status']) ?? FriendshipStatus.none,
      friendCount: _readInt(map['friend_count']),
    );
  }
}

class FriendData {
  const FriendData({
    required this.id,
    required this.friendsSince,
    this.name,
    this.avatarUrl,
  });

  final String id;
  final String? name;
  final String? avatarUrl;
  final DateTime friendsSince;

  factory FriendData.fromJson(Object? json) {
    final map = _readMap(json);
    return FriendData(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
      friendsSince: _readDateTime(map['friends_since']),
    );
  }
}

/// A pending request; [id] is the other person.
class FriendRequestData {
  const FriendRequestData({
    required this.id,
    required this.requestedAt,
    this.name,
    this.avatarUrl,
  });

  final String id;
  final String? name;
  final String? avatarUrl;
  final DateTime requestedAt;

  factory FriendRequestData.fromJson(Object? json) {
    final map = _readMap(json);
    return FriendRequestData(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
      requestedAt: _readDateTime(map['requested_at']),
    );
  }
}

class UserPublicData {
  const UserPublicData({
    required this.id,
    required this.registeredAt,
    required this.observationCount,
    required this.totalLikesReceived,
    required this.commentCount,
    required this.allowPublicActivityView,
    this.isBlockedByViewer = false,
    this.friendCount = 0,
    this.friendshipStatus,
    this.name,
    this.avatarUrl,
    this.bio,
  });

  final String id;
  final String? name;
  final String? avatarUrl;
  final String? bio;
  final DateTime registeredAt;
  final int observationCount;
  final int totalLikesReceived;
  final int commentCount;
  final bool allowPublicActivityView;

  /// True when the signed-in viewer has blocked this user.
  final bool isBlockedByViewer;

  /// Public to everyone: active friends only.
  final int friendCount;

  /// The signed-in viewer's relation to this user; null for guests and on
  /// the viewer's own profile.
  final FriendshipStatus? friendshipStatus;

  factory UserPublicData.fromJson(Object? json) {
    final map = _readMap(json);
    return UserPublicData(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
      bio: _readStringOrNull(map['bio']),
      registeredAt: _readDateTime(map['registered_at']),
      observationCount: _readInt(map['observation_count']),
      totalLikesReceived: _readInt(map['total_likes_received']),
      commentCount: _readInt(map['comment_count']),
      allowPublicActivityView:
          _readBoolOrNull(map['allow_public_activity_view']) ?? true,
      isBlockedByViewer: _readBoolOrNull(map['is_blocked_by_viewer']) ?? false,
      friendCount: _readInt(map['friend_count']),
      friendshipStatus: FriendshipStatus.fromJson(map['friendship_status']),
    );
  }
}

class BlockedUserData {
  const BlockedUserData({
    required this.id,
    required this.blockedAt,
    this.name,
    this.avatarUrl,
  });

  final String id;
  final String? name;
  final String? avatarUrl;
  final DateTime blockedAt;

  factory BlockedUserData.fromJson(Object? json) {
    final map = _readMap(json);
    return BlockedUserData(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
      blockedAt: _readDateTime(map['blocked_at']),
    );
  }
}

class LeaderboardEntryData {
  const LeaderboardEntryData({
    required this.rank,
    required this.user,
    required this.observationCount,
    required this.likeCount,
  });

  final int rank;
  final LeaderboardUserData user;
  final int observationCount;
  final int likeCount;

  factory LeaderboardEntryData.fromJson(Object? json) {
    final map = _readMap(json);
    return LeaderboardEntryData(
      rank: _readInt(map['rank']),
      user: LeaderboardUserData.fromJson(map['user']),
      observationCount: _readInt(map['observation_count']),
      likeCount: _readInt(map['like_count']),
    );
  }
}

class LeaderboardUserData {
  const LeaderboardUserData({
    required this.id,
    required this.name,
    required this.avatarUrl,
  });

  final String id;
  final String? name;
  final String? avatarUrl;

  factory LeaderboardUserData.fromJson(Object? json) {
    final map = _readMap(json);
    return LeaderboardUserData(
      id: _readString(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
    );
  }
}

class CommentUserData {
  const CommentUserData({
    this.id,
    this.name,
    this.avatarUrl,
  });

  final String? id;
  final String? name;
  final String? avatarUrl;

  factory CommentUserData.fromJson(Object? json) {
    final map = _readMap(json);
    return CommentUserData(
      id: _readStringOrNull(map['id']),
      name: _readStringOrNull(map['name']),
      avatarUrl: _readStringOrNull(map['avatar_url']),
    );
  }
}

class CommentData {
  const CommentData({
    required this.id,
    required this.postId,
    required this.content,
    required this.createdAt,
    this.user,
    this.lostPetId,
    this.adoptionPostId,
    this.forumTopicId,
    this.parentCommentId,
    this.editedAt,
    this.editUntil,
    this.forumTopicTitle,
    this.likeCount = 0,
    this.isLikedByMe = false,
  });

  final String id;
  final String? postId;
  final String? lostPetId;
  final String? adoptionPostId;
  final String? forumTopicId;
  final String? parentCommentId;
  final CommentUserData? user;
  final String content;
  final DateTime createdAt;
  final DateTime? editedAt;
  final DateTime? editUntil;

  /// The topic of a forum reply; only in a user's comment list (E2E-09).
  final String? forumTopicTitle;
  final int likeCount;
  final bool isLikedByMe;

  CommentData copyWith({
    String? content,
    DateTime? editedAt,
  }) {
    return CommentData(
      id: id,
      postId: postId,
      lostPetId: lostPetId,
      adoptionPostId: adoptionPostId,
      forumTopicId: forumTopicId,
      parentCommentId: parentCommentId,
      user: user,
      content: content ?? this.content,
      createdAt: createdAt,
      editedAt: editedAt ?? this.editedAt,
      editUntil: editUntil,
      forumTopicTitle: forumTopicTitle,
      likeCount: likeCount,
      isLikedByMe: isLikedByMe,
    );
  }

  factory CommentData.fromJson(Object? json) {
    final map = _readMap(json);
    return CommentData(
      id: _readString(map['id']),
      postId: _readStringOrNull(map['post_id']),
      lostPetId: _readStringOrNull(map['lost_pet_id']),
      adoptionPostId: _readStringOrNull(map['adoption_post_id']),
      forumTopicId: _readStringOrNull(map['forum_topic_id']),
      parentCommentId: _readStringOrNull(map['parent_comment_id']),
      user: map['user'] == null ? null : CommentUserData.fromJson(map['user']),
      content: _readString(map['content']),
      createdAt: _readDateTime(map['created_at']),
      editedAt: _readDateTimeOrNull(map['edited_at']),
      editUntil: _readDateTimeOrNull(map['edit_until']),
      forumTopicTitle: _readStringOrNull(map['forum_topic_title']),
      likeCount: _readInt(map['like_count']),
      isLikedByMe: _readBoolOrNull(map['is_liked_by_me']) ?? false,
    );
  }
}

/// The fixed Forum category keys, in display order (ADR-0026).
const forumCategoryKeys = <String>[
  'health',
  'food_care',
  'behavior',
  'street_cats',
  'about_app',
];

class ForumMetaData {
  const ForumMetaData({required this.categories, this.chatUrl});

  final List<String> categories;

  /// The external Telegram chat; null hides the card.
  final String? chatUrl;

  factory ForumMetaData.fromJson(Object? json) {
    final map = _readMap(json);
    final url = _readStringOrNull(map['chat_url'])?.trim();
    return ForumMetaData(
      categories: _readListOrEmpty(map['categories'])
          .map((item) => _readString(item))
          .toList(growable: false),
      chatUrl: url == null || url.isEmpty ? null : url,
    );
  }
}

class ForumTopicPhotoData {
  const ForumTopicPhotoData({required this.photoUrl, this.thumbUrl});

  final String photoUrl;
  final String? thumbUrl;

  factory ForumTopicPhotoData.fromJson(Object? json) {
    final map = _readMap(json);
    return ForumTopicPhotoData(
      photoUrl: _readString(map['photo_url']),
      thumbUrl: _readStringOrNull(map['thumb_url']),
    );
  }
}

class ForumTopicData {
  const ForumTopicData({
    required this.id,
    required this.category,
    required this.title,
    required this.preview,
    required this.lastActivityAt,
    required this.createdAt,
    this.body,
    this.author,
    this.thumbUrl,
    this.photoCount = 0,
    this.photos = const [],
    this.isPinned = false,
    this.replyCount = 0,
    this.likeCount = 0,
    this.isLikedByMe = false,
    this.editedAt,
  });

  final String id;
  final String category;
  final String title;
  final String preview;

  /// Full text; only on the topic page (the list sends [preview]).
  final String? body;
  final PostAuthorData? author;
  final String? thumbUrl;
  final int photoCount;
  final List<ForumTopicPhotoData> photos;
  final bool isPinned;
  final int replyCount;
  final int likeCount;
  final bool isLikedByMe;
  final DateTime lastActivityAt;
  final DateTime createdAt;
  final DateTime? editedAt;

  factory ForumTopicData.fromJson(Object? json) {
    final map = _readMap(json);
    return ForumTopicData(
      id: _readString(map['id']),
      category: _readString(map['category']),
      title: _readString(map['title']),
      preview: _readStringOrNull(map['preview']) ?? '',
      body: _readStringOrNull(map['body']),
      author:
          map['author'] == null ? null : PostAuthorData.fromJson(map['author']),
      thumbUrl: _readStringOrNull(map['thumb_url']),
      photoCount: _readInt(map['photo_count']),
      photos: _readListOrEmpty(map['photos'])
          .map(ForumTopicPhotoData.fromJson)
          .toList(growable: false),
      isPinned: _readBoolOrNull(map['is_pinned']) ?? false,
      replyCount: _readInt(map['reply_count']),
      likeCount: _readInt(map['like_count']),
      isLikedByMe: _readBoolOrNull(map['is_liked_by_me']) ?? false,
      lastActivityAt: _readDateTime(map['last_activity_at']),
      createdAt: _readDateTime(map['created_at']),
      editedAt: _readDateTimeOrNull(map['edited_at']),
    );
  }
}

/// What a like belongs to (docs/API.md, Feature: Likes). Comments include Forum replies.
enum LikeTarget {
  post,
  lostPet,
  adoptionPost,
  forumTopic,
  comment;

  /// The item's API path, without the `/likes` suffix.
  String path(String id) => switch (this) {
        LikeTarget.post => 'posts/$id',
        LikeTarget.lostPet => 'lost-pets/$id',
        LikeTarget.adoptionPost => 'adoption-posts/$id',
        LikeTarget.forumTopic => 'forum/topics/$id',
        LikeTarget.comment => 'comments/$id',
      };
}

class LikeData {
  const LikeData({
    required this.liked,
    required this.likeCount,
  });

  final bool liked;
  final int likeCount;

  factory LikeData.fromJson(Object? json) {
    final map = _readMap(json);
    return LikeData(
      liked: _readBool(map['liked']),
      likeCount: _readInt(map['like_count']),
    );
  }
}

class ReportTargetData {
  const ReportTargetData({
    required this.id,
    required this.targetType,
    this.title,
    this.subtitle,
    this.status,
    this.isPublic,
    this.isActive,
    this.deletedAt,
  });

  final String id;
  final String targetType;
  final String? title;
  final String? subtitle;
  final String? status;
  final bool? isPublic;
  final bool? isActive;
  final DateTime? deletedAt;

  factory ReportTargetData.fromJson(Object? json) {
    final map = _readMap(json);
    return ReportTargetData(
      id: _readString(map['id']),
      targetType: _readString(map['target_type']),
      title: _readStringOrNull(map['title']),
      subtitle: _readStringOrNull(map['subtitle']),
      status: _readStringOrNull(map['status']),
      isPublic: _readBoolOrNull(map['is_public']),
      isActive: _readBoolOrNull(map['is_active']),
      deletedAt: _readDateTimeOrNull(map['deleted_at']),
    );
  }
}

class ReportData {
  const ReportData({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.status,
    required this.createdAt,
    this.reporter,
    this.target,
    this.reason,
    this.metadata,
    this.handledBy,
    this.handledAt,
  });

  final String id;
  final CommentUserData? reporter;
  final String targetType;
  final String targetId;
  final ReportTargetData? target;
  final String? reason;
  final Map<String, Object?>? metadata;
  final String status;
  final CommentUserData? handledBy;
  final DateTime? handledAt;
  final DateTime createdAt;

  factory ReportData.fromJson(Object? json) {
    final map = _readMap(json);
    final metadata = map['metadata'];
    return ReportData(
      id: _readString(map['id']),
      reporter: map['reporter'] == null
          ? null
          : CommentUserData.fromJson(map['reporter']),
      targetType: _readString(map['target_type']),
      targetId: _readString(map['target_id']),
      target: map['target'] == null
          ? null
          : ReportTargetData.fromJson(map['target']),
      reason: _readStringOrNull(map['reason']),
      metadata: metadata is Map ? metadata.cast<String, Object?>() : null,
      status: _readString(map['status']),
      handledBy: map['handled_by'] == null
          ? null
          : CommentUserData.fromJson(map['handled_by']),
      handledAt: _readDateTimeOrNull(map['handled_at']),
      createdAt: _readDateTime(map['created_at']),
    );
  }
}

Map<String, Object?> _readMap(Object? json) {
  if (json is Map<String, Object?>) {
    return json;
  }
  if (json is Map) {
    return json.cast<String, Object?>();
  }
  throw const FormatException('Expected JSON object.');
}

List<Object?> _readList(Object? json) {
  if (json is List<Object?>) {
    return json;
  }
  if (json is List) {
    return json.cast<Object?>();
  }
  throw const FormatException('Expected JSON array.');
}

List<Object?> _readListOrEmpty(Object? json) {
  if (json == null) {
    return const [];
  }
  return _readList(json);
}

String _readString(Object? value) {
  if (value is String && value.isNotEmpty) {
    return value;
  }
  throw const FormatException('Expected non-empty string.');
}

String? _readStringOrNull(Object? value) {
  if (value is String && value.isNotEmpty) {
    return value;
  }
  return null;
}

bool _readBool(Object? value) {
  if (value is bool) {
    return value;
  }
  if (value is String) {
    return value.toLowerCase() == 'true';
  }
  return false;
}

bool? _readBoolOrNull(Object? value) {
  if (value == null) {
    return null;
  }
  return _readBool(value);
}

int _readInt(Object? value, {int fallback = 0}) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return fallback;
}

double? _readDoubleOrNull(Object? value) {
  if (value == null) {
    return null;
  }
  return _readDouble(value);
}

double _readDouble(Object? value) {
  if (value is double) {
    return value;
  }
  if (value is int) {
    return value.toDouble();
  }
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value) ?? 0;
  }
  throw const FormatException('Expected number.');
}

DateTime _readDateTime(Object? value) {
  final parsed = _readDateTimeOrNull(value);
  if (parsed == null) {
    throw const FormatException('Expected datetime.');
  }
  return parsed;
}

DateTime? _readDateTimeOrNull(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is String && value.isNotEmpty) {
    return DateTime.parse(value);
  }
  return null;
}

GeoPoint? _readNullableGeoPoint(Object? value) {
  if (value == null) {
    return null;
  }
  return GeoPoint.fromJson(value);
}
