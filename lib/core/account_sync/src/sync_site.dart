// Project imports:
import '../../posts/post/types.dart';

/// A liked or bookmarked image. Some sites don't list the MD5.
typedef SyncItem = ({int? postId, String? md5});

enum SyncFailureReason {
  /// The site asked to slow down.
  rateLimited,

  /// The site or the connection is down for now.
  unavailable,

  /// The login is missing or no longer works.
  unauthorized,

  /// This one request will never work.
  rejected,
}

class SyncFailure implements Exception {
  const SyncFailure(this.reason, {this.retryAfter, this.message});

  final SyncFailureReason reason;
  final Duration? retryAfter;
  final String? message;

  @override
  String toString() => 'SyncFailure(${reason.name}, $message)';
}

/// What a sync needs from a site. Requests throw [SyncFailure].
abstract interface class SyncSite {
  int get id;

  /// Shortest time between two requests.
  Duration get pace;

  /// How many MD5s one [findByMd5] request can take.
  int get lookupBatchSize;

  /// One page of likes, empty after the last one.
  Future<List<SyncItem>> likes(int page);

  /// Saved in the app, so this makes no request.
  Future<List<SyncItem>> bookmarks();

  /// The MD5 of a post, or null if it has none.
  Future<String?> md5Of(int postId);

  /// Posts by MD5. Those the site doesn't have are left out.
  Future<Map<String, Post>> findByMd5(List<String> md5s);

  /// Whether the user liked a post, or null if there is no way to tell.
  Future<bool?> isLiked(Post post);

  Future<void> like(Post post);

  /// Saved in the app, so this makes no request.
  Future<void> bookmark(Post post);
}
