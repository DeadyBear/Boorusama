// Dart imports:
import 'dart:async';
import 'dart:collection';
import 'dart:math';

// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:collection/collection.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../errors/types.dart';
import '../../multi_search/types.dart';
import '../../posts/post/types.dart';
import 'followed_artists.dart';

const _kPageSize = 40;
const _kMaxFailures = 3;

/// Groups this small are taken at their word when they find nothing.
const _kSmallGroup = 5;

typedef FollowingFetcher = PostsOrErrorCore<Post> Function(
  BooruConfig site,
  List<String> artists,
  int page,
);

/// A site and the names it has for the artists, as many as fit in each search.
typedef FollowingSource = ({BooruConfig site, List<List<String>> groups});

/// Lists the posts of many artists on several sites, newest first.
class FollowingSession {
  FollowingSession({
    required this.sources,
    required this.fetcher,
    this.actionSites = const [],
    this.seen = const {},
    this.onSeen,
    this.pause = const Duration(milliseconds: 700),
    this.timeout = const Duration(seconds: 20),
  });

  final List<FollowingSource> sources;
  final FollowingFetcher fetcher;

  /// Sites that likes and bookmarks apply to, besides those of [sources].
  final List<BooruConfig> actionSites;

  /// The newest post of each site when the feed was last opened.
  final Map<String, int> seen;
  final void Function(Map<String, int> newest)? onSeen;

  /// Time between two requests to the same site.
  final Duration pause;
  final Duration timeout;

  /// New posts found so far.
  final newCount = ValueNotifier(0);
  final failedSites = ValueNotifier<Set<String>>({});

  final _ids = <(int, int), int>{};
  final _lastRequests = <int, DateTime>{};
  late var _run = _createRun();
  var _disposed = false;

  late final List<BooruConfig> sites = [
    for (final source in sources) source.site,
    for (final site in actionSites)
      if (sources.every((e) => e.site.id != site.id)) site,
  ];

  Iterable<MultiSearchPost> get posts => _run.posts;

  bool isNew(MultiSearchPost post) => post.copies.all.any(_isNewCopy);

  bool _isNewCopy(PostCopy copy) => switch (seen[copy.site.tagNamesKey]) {
    final last? => copy.post.id > last,
    // Everything would be new the first time.
    null => false,
  };

  PostsOrErrorCore<MultiSearchPost> fetch(int page) => TaskEither(() {
    if (page <= 1) _run = _createRun();
    final run = _run;
    // The grid asks for its first page while building, too early for the
    // notifiers.
    return Future.microtask(() => _fetchNext(run, isFirst: page <= 1));
  });

  _Run _createRun() => _Run([
    for (final (:site, :groups) in sources)
      for (final artists in groups) _Cursor(site, artists),
  ]);

  Future<Either<BooruError, PostResult<MultiSearchPost>>> _fetchNext(
    _Run run, {
    required bool isFirst,
  }) async {
    final fresh = <MultiSearchPost>[];
    final errors = <int, BooruError>{};

    while (fresh.length < _kPageSize) {
      // The next post could be from any search, so all of them have to be
      // known. Searches that fail are left out until the next page.
      final empty = run.cursors.where(
        (e) => e.buffer.isEmpty && !e.finished && !e.failed,
      );
      if (empty.isNotEmpty) {
        await Future.wait([
          for (final cursors in empty.groupListsBy((e) => e.site.id).values)
            _loadInTurn(run, cursors, errors),
        ]);
        continue;
      }

      final next = run.newest;
      if (next == null) break;
      if (_add(run, next.site, next.take()) case final post?) fresh.add(post);
    }

    for (final cursor in run.cursors) {
      cursor.failed = false;
    }
    if (!_disposed && identical(run, _run)) {
      failedSites.value = {
        for (final source in sources)
          if (errors.containsKey(source.site.id)) source.site.name,
      };
      newCount.value = run.posts.where(isNew).length;
      if (isFirst) _reportSeen(run, errors.keys.toSet());
    }
    if (fresh.isEmpty && errors.isNotEmpty) {
      return Either.left(errors.values.first);
    }

    return Either.of(PostResult(posts: fresh, total: null));
  }

  Future<void> _loadInTurn(
    _Run run,
    List<_Cursor> cursors,
    Map<int, BooruError> errors,
  ) async {
    for (final cursor in cursors) {
      final id = cursor.site.id;
      if (_lastRequests[id] case final last?) {
        final wait = pause - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      if (_disposed || !identical(run, _run)) {
        cursor.finished = true;
        continue;
      }
      _lastRequests[id] = DateTime.now();

      if (await _load(run, cursor) case final error?) {
        errors[id] = error;
        cursor.failed = true;
        if (++cursor.failures >= _kMaxFailures) cursor.finished = true;
      }
    }
  }

  Future<BooruError?> _load(_Run run, _Cursor cursor) async {
    Either<BooruError, PostResult<Post>> result;
    try {
      result = await fetcher(
        cursor.site,
        cursor.artists,
        cursor.page,
      ).run().timeout(timeout);
    } catch (e) {
      result = Either.left(UnknownError(error: e, message: e.toString()));
    }

    return result.fold(
      (error) {
        if (!cursor.canSplit || !_isRefusal(error)) return error;
        run.split(cursor);
        return null;
      },
      (data) {
        final posts = data.posts;
        if (cursor.canSplit && _wasIgnored(cursor, posts)) {
          run.split(cursor);
          return null;
        }

        final fresh = [
          for (final post in posts)
            if (cursor.known.add(post.id)) post,
        ];
        cursor
          ..failures = 0
          ..page += 1
          // Some sites repeat their last page forever.
          ..finished = fresh.isEmpty
          ..buffer.addAll(fresh);
        return null;
      },
    );
  }

  /// Whether the site turned down the search itself, which fewer artists can
  /// fix.
  bool _isRefusal(BooruError error) => switch (error) {
    ServerError(:final httpStatusCode?) =>
      httpStatusCode >= 400 &&
          httpStatusCode != 401 &&
          httpStatusCode != 403 &&
          httpStatusCode != 429 &&
          httpStatusCode < 502,
    _ => false,
  };

  /// Whether the answer looks like the site didn't understand the search.
  bool _wasIgnored(_Cursor cursor, List<Post> posts) {
    if (posts.isEmpty) return cursor.artists.length > _kSmallGroup;

    final artists = cursor.artists.toSet();
    return posts.every(
      (post) => post.tags.every((e) => !artists.contains(normalizeArtist(e))),
    );
  }

  /// Null if the image is listed already.
  MultiSearchPost? _add(_Run run, BooruConfig site, Post post) {
    final key = (site.id, post.id);
    if (run.byCopy.containsKey(key)) return null;

    final copy = (site: site, post: post);
    final md5 = md5KeyOf(post);
    if (run.byMd5[md5] case final existing?) {
      existing.copies.add(copy);
      run.byCopy[key] = existing;
      return null;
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
    return item;
  }

  /// Leaves out sites that failed, so their posts are still new next time.
  void _reportSeen(_Run run, Set<int> failed) {
    final newest = {...seen};
    for (final cursor in run.cursors) {
      if (failed.contains(cursor.site.id) || cursor.known.isEmpty) continue;

      final key = cursor.site.tagNamesKey;
      newest[key] = max(newest[key] ?? 0, cursor.known.max);
    }
    onSeen?.call(newest);
  }

  void dispose() {
    _disposed = true;
    newCount.dispose();
    failedSites.dispose();
  }
}

class _Run {
  _Run(this.cursors);

  final List<_Cursor> cursors;
  final posts = <MultiSearchPost>[];
  final byMd5 = <String?, MultiSearchPost>{};
  final byCopy = <(int, int), MultiSearchPost>{};
  DateTime? _last;

  void split(_Cursor cursor) {
    final half = cursor.artists.length ~/ 2;
    cursors
      ..remove(cursor)
      ..add(_Cursor(cursor.site, cursor.artists.sublist(0, half)))
      ..add(_Cursor(cursor.site, cursor.artists.sublist(half)));
  }

  /// The search with the newest post that isn't listed yet.
  _Cursor? get newest {
    final loaded = cursors.where((e) => e.buffer.isNotEmpty);
    if (loaded.isEmpty) return null;

    // Posts without a date go between those with one.
    final now = _last ?? DateTime.now();
    DateTime dateOf(_Cursor cursor) => cursor.nextDate ?? now;

    final next = loaded.reduce((a, b) {
      final order = dateOf(a).compareTo(dateOf(b));
      if (order != 0) return order > 0 ? a : b;
      return a.taken <= b.taken ? a : b;
    });
    _last = dateOf(next);
    return next;
  }
}

class _Cursor {
  _Cursor(this.site, this.artists);

  final BooruConfig site;
  final List<String> artists;
  final buffer = Queue<Post>();
  final known = <int>{};
  var page = 1;
  var taken = 0;
  var failures = 0;
  var failed = false;
  var finished = false;
  DateTime? _lastDate;

  bool get canSplit => page == 1 && artists.length > 1;

  /// Never later than the post before it, as some dates are of the last edit.
  DateTime? get nextDate => switch ((dateOfPost(buffer.first), _lastDate)) {
    (final date?, final last?) => date.isAfter(last) ? last : date,
    (final date, final last) => date ?? last,
  };

  Post take() {
    _lastDate = nextDate;
    taken++;
    return buffer.removeFirst();
  }
}

DateTime? dateOfPost(Post post) => switch (post) {
  Post(:final createdAt?) => createdAt,
  ChangedAt(:final changedAt) => changedAt,
  _ => null,
};
