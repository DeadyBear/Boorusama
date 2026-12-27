// Dart imports:
import 'dart:async';
import 'dart:math';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:foundation/foundation.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../errors/types.dart';
import '../../posts/post/types.dart';
import 'multi_search_post.dart';

const _kMaxFailures = 3;

/// How many site pages to skip through when they only hold known images.
const _kMaxRounds = 10;

typedef MultiSearchFetcher = PostsOrErrorCore<Post> Function(
  BooruConfig site,
  int page,
);

enum MultiSearchSiteStatus { loading, ready, failed, finished }

/// Pages through several sites at once and lists each image a single time.
class MultiSearchSession {
  MultiSearchSession({
    required this.sites,
    required this.fetcher,
    this.accepts,
    this.timeout = const Duration(seconds: 20),
  });

  final List<BooruConfig> sites;
  final MultiSearchFetcher fetcher;

  /// Leaves out posts the site couldn't be asked to leave out.
  final bool Function(BooruConfig site, Post post)? accepts;
  final Duration timeout;

  /// Status of each site by profile ID.
  final statuses = ValueNotifier<Map<int, MultiSearchSiteStatus>>({});

  final _ids = <(int, int), int>{};
  late var _run = _Run(sites);
  var _disposed = false;

  Iterable<MultiSearchPost> get posts => _run.posts;

  PostsOrErrorCore<MultiSearchPost> fetch(int page) => TaskEither(() {
    if (page <= 1) _run = _Run(sites);

    // The grid asks for its first page while building, too early for [statuses]
    // to notify anyone.
    final run = _run;
    return Future.microtask(() => _fetchNext(run));
  });

  Future<Either<BooruError, PostResult<MultiSearchPost>>> _fetchNext(
    _Run run,
  ) async {
    for (var round = 0; round < _kMaxRounds; round++) {
      final active = run.active;
      if (active.isEmpty) break;

      final results = await Future.wait([
        for (final site in active) _load(run, site),
      ]);

      final errors = results.map((e) => e.error).nonNulls;
      if (errors.length == results.length) return Either.left(errors.first);

      for (final result in results) {
        if (result.error != null && ++result.site.failures >= _kMaxFailures) {
          result.site.finished = true;
        }
      }

      final fresh = _merge(run, results);
      if (fresh.isNotEmpty) {
        return Either.of(PostResult(posts: fresh, total: null));
      }
    }

    return Either.of(const PostResult(posts: [], total: null));
  }

  Future<_SiteResult> _load(_Run run, _SiteCursor site) async {
    _setStatus(run, site, MultiSearchSiteStatus.loading);

    Either<BooruError, PostResult<Post>> result;
    try {
      result = await fetcher(site.config, site.page).run().timeout(timeout);
    } catch (e) {
      result = Either.left(UnknownError(error: e, message: e.toString()));
    }

    return result.fold(
      (error) {
        _setStatus(run, site, MultiSearchSiteStatus.failed);
        return (site: site, posts: const <Post>[], error: error);
      },
      (data) {
        final posts = data.posts;
        // Some sites repeat their last page forever.
        final nothingNew = posts.every(
          (post) =>
              run.byCopy.containsKey((site.config.id, post.id)) ||
              run.rejected.contains((site.config.id, post.id)),
        );
        site
          ..failures = 0
          ..page += 1
          ..finished = nothingNew;
        _setStatus(
          run,
          site,
          nothingNew
              ? MultiSearchSiteStatus.finished
              : MultiSearchSiteStatus.ready,
        );
        return (site: site, posts: posts, error: null);
      },
    );
  }

  /// Takes turns between the sites, so none of them pushes the rest down.
  List<MultiSearchPost> _merge(_Run run, List<_SiteResult> results) {
    final fresh = <MultiSearchPost>[];
    final longest = results.map((e) => e.posts.length).fold(0, max);

    for (var i = 0; i < longest; i++) {
      for (final result in results) {
        if (i >= result.posts.length) continue;

        final post = result.posts[i];
        final site = result.site.config;
        final key = (site.id, post.id);
        if (run.byCopy.containsKey(key)) continue;
        if (accepts?.call(site, post) == false) {
          run.rejected.add(key);
          continue;
        }

        final copy = (site: site, post: post);
        final md5 = md5KeyOf(post);

        if (run.byMd5[md5] case final existing?) {
          existing.copies.add(copy);
          run.byCopy[key] = existing;
          continue;
        }

        final item = MultiSearchPost(
          // Negative, so it never matches a real post ID.
          id: _ids.putIfAbsent(key, () => -(_ids.length + 1)),
          primary: copy,
          sites: sites,
        );
        run.byCopy[key] = item;
        if (md5 != null) run.byMd5[md5] = item;
        run.posts.add(item);
        fresh.add(item);
      }
    }

    return fresh;
  }

  void _setStatus(_Run run, _SiteCursor site, MultiSearchSiteStatus status) {
    if (_disposed || !identical(run, _run)) return;

    statuses.value = {...statuses.value, site.config.id: status};
  }

  void dispose() {
    _disposed = true;
    statuses.dispose();
  }
}

typedef _SiteResult = ({
  _SiteCursor site,
  List<Post> posts,
  BooruError? error,
});

class _Run {
  _Run(List<BooruConfig> sites)
    : cursors = [for (final site in sites) _SiteCursor(site)];

  final List<_SiteCursor> cursors;
  final posts = <MultiSearchPost>[];
  final byMd5 = <String?, MultiSearchPost>{};
  final byCopy = <(int, int), MultiSearchPost>{};
  final rejected = <(int, int)>{};

  List<_SiteCursor> get active => [
    for (final cursor in cursors)
      if (!cursor.finished) cursor,
  ];
}

class _SiteCursor {
  _SiteCursor(this.config);

  final BooruConfig config;
  var page = 1;
  var failures = 0;
  var finished = false;
}
