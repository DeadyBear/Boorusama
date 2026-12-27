// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:retriable/retriable.dart';

// Project imports:
import '../../bookmarks/providers.dart';
import '../../bookmarks/types.dart';
import '../../boorus/booru/types.dart';
import '../../boorus/engine/providers.dart';
import '../../boorus/engine/types.dart';
import '../../configs/config/types.dart';
import '../../errors/types.dart';
import '../../multi_search/types.dart';
import '../../posts/favorites/providers.dart';
import '../../posts/favorites/src/data/providers.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/types.dart';
import '../../search/queries/providers.dart';
import 'sync_site.dart';

const _kTimeout = Duration(seconds: 45);
const _kLikesPageSize = 50;

/// Creates the site for a profile. Replaced in tests.
final syncSiteProvider = Provider.family<SyncSite, BooruConfig>(
  BooruSyncSite.new,
);

class BooruSyncSite implements SyncSite {
  BooruSyncSite(this._ref, this.config);

  final Ref _ref;
  final BooruConfig config;

  BooruConfigAuth get _auth => config.auth;

  /// The profile without its filters, which would hide likes and matches.
  late final _search = BooruConfigSearch(
    auth: _auth,
    filter: const BooruConfigSearchFilter(
      ratingFilter: BooruConfigRatingFilter.none,
      granularRatingFilters: null,
      alwaysIncludeTags: null,
      deletedItemBehavior: BooruConfigDeletedItemBehavior.show,
      bannedPostVisibility: BooruConfigBannedPostVisibility.show,
      blacklistConfigs: null,
    ),
  );

  BooruRepository? get _repo =>
      _ref.read(booruEngineRegistryProvider).getRepository(_auth.booruType);

  bool get _takesMd5List => switch (_auth.booruType) {
    BooruType.danbooru || BooruType.e621 => true,
    _ => false,
  };

  @override
  int get id => config.id;

  // Well below the known limits. The runner slows down further if asked to.
  @override
  Duration get pace => switch (_auth.booruType) {
    BooruType.gelbooruV2 => const Duration(milliseconds: 2000),
    _ => const Duration(milliseconds: 1200),
  };

  @override
  int get lookupBatchSize => _takesMd5List ? 50 : 1;

  @override
  Future<List<SyncItem>> likes(int page) => _guard(() async {
    final request = _repo?.favoritePosts(_ref, _search, page);
    if (request == null) {
      throw const SyncFailure(SyncFailureReason.unauthorized);
    }
    final posts = await _run(request);
    _ref.read(favoritesProvider(_auth).notifier).remember([
      for (final post in posts) post.id,
    ]);

    return [for (final post in posts) (postId: post.id, md5: md5KeyOf(post))];
  });

  @override
  Future<List<SyncItem>> bookmarks() async {
    final repo = await _ref.read(bookmarkRepoProvider.future);
    final all = await repo.getAllBookmarksOrEmpty(
      imageUrlResolver: (booruId) =>
          _ref.read(bookmarkUrlResolverProvider(booruId)),
    );
    final host = Uri.tryParse(_auth.url)?.host;

    return [
      for (final bookmark in all)
        if (bookmark.booruId == _auth.booruIdHint &&
            // Sites with the same software share the ID.
            switch (Uri.tryParse(bookmark.sourceUrl)?.host) {
              null || '' => true,
              final source => source == host,
            })
          (postId: bookmark.postId, md5: parseMd5(bookmark.md5)),
    ];
  }

  @override
  Future<String?> md5Of(int postId) => _guard(() async {
    final posts = await _find('id:$postId', limit: 1);

    return switch (posts.where((post) => post.id == postId).firstOrNull) {
      final post? => md5KeyOf(post),
      null => null,
    };
  });

  @override
  Future<Map<String, Post>> findByMd5(List<String> md5s) => _guard(() async {
    final wanted = md5s.toSet();
    final posts = await _find('md5:${md5s.join(',')}', limit: md5s.length);

    return {
      for (final post in posts)
        if (md5KeyOf(post) case final md5? when wanted.contains(md5)) md5: post,
    };
  });

  @override
  Future<bool?> isLiked(Post post) => _guard(() async {
    final login = _auth.login;
    if (login == null || login.isEmpty) return null;

    final repo = _ref.read(favoriteRepoProvider(_auth));
    if (repo.isPostFavorited(post)) return true;

    switch (_auth.booruType) {
      case BooruType.danbooru || BooruType.shimmie2:
        return (await repo.filterFavoritedPosts([post.id])).contains(post.id);
      case BooruType.e621:
        // Its posts say so themselves.
        return false;
      case BooruType.gelbooru:
        final found = await _find('fav:$login id:${post.id}', limit: 1);
        return found.any((e) => e.id == post.id);
      case BooruType.gelbooruV2:
        // Only has a list of all likes, newest first.
        final newest = await _repo?.favoritePosts(_ref, _search, 1)?.run();
        final posts = newest?.fold((_) => null, (result) => result.posts);
        if (posts == null) return null;
        if (posts.any((e) => e.id == post.id)) return true;
        return posts.length < _kLikesPageSize ? false : null;
      // ignore: no_default_cases
      default:
        return null;
    }
  });

  @override
  Future<void> like(Post post) => _guard(() async {
    final repo = _repo;
    if (repo == null) throw const SyncFailure(SyncFailureReason.unauthorized);

    try {
      await repo.favoriteOrThrow(_ref, _auth, post);
    } catch (e) {
      // Some sites treat liking a post twice as an error.
      final failure = toSyncFailure(e);
      final alreadyLiked =
          failure.reason == SyncFailureReason.rejected &&
          (failure.message ?? '').toLowerCase().contains('already');
      if (!alreadyLiked) throw failure;
    }
  });

  @override
  Future<void> bookmark(Post post) async {
    var failed = false;
    await _ref.read(bookmarkProvider.notifier).addBookmarks(
      _auth,
      [post],
      onError: () => failed = true,
    );
    if (failed) throw StateError('Bookmark not saved');
  }

  Future<List<Post>> _find(String tag, {required int limit}) => _run(
    _ref
        .read(postRepoProvider(_search))
        .getPostsFromController(
          multiSearchTags(tag, _ref.read(queryLanguageProvider(_auth))),
          1,
          limit: limit,
          options: PostFetchOptions.raw,
        ),
  );

  Future<List<Post>> _run(PostsOrError<Post> request) async =>
      (await request.run()).fold(
        (error) => throw error,
        (result) => result.posts,
      );

  Future<T> _guard<T>(Future<T> Function() send) async {
    try {
      return await send().timeout(_kTimeout);
    } catch (e) {
      throw toSyncFailure(e);
    }
  }
}

SyncFailure toSyncFailure(Object error) => switch (error) {
  final SyncFailure failure => failure,
  DioException(:final response?) => _fromStatus(
    response.statusCode,
    '${response.data}',
    retryAfter: retryAfterFromHeaders(response.headers),
  ),
  ServerError(:final httpStatusCode, :final message) => _fromStatus(
    httpStatusCode,
    message,
  ),
  _ => SyncFailure(SyncFailureReason.unavailable, message: '$error'),
};

SyncFailure _fromStatus(
  int? status,
  String message, {
  Duration? retryAfter,
}) => SyncFailure(
  switch (status) {
    401 => SyncFailureReason.unauthorized,
    // Sites and their proxies also answer 403 to too many requests.
    403 || 429 => SyncFailureReason.rateLimited,
    null || 400 || 404 || 410 || 422 => SyncFailureReason.rejected,
    _ => SyncFailureReason.unavailable,
  },
  retryAfter: retryAfter,
  message: message,
);
