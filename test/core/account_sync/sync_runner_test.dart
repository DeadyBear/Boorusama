// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/account_sync/providers.dart';
import 'package:boorusama/core/account_sync/types.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/posts/post/types.dart';

import '../../support/boorusama_test_runtime.dart';
import '../../support/fakes/test_post.dart';

String _md5(int n) => n.toRadixString(16).padLeft(32, '0');

class _Clock {
  var time = DateTime(2026);
  final waits = <Duration>[];

  DateTime now() => time;

  Future<void> delay(Duration duration) async {
    waits.add(duration);
    time = time.add(duration);
  }
}

class _FakeSite implements SyncSite {
  _FakeSite(
    this.id, {
    Set<int> has = const {},
    List<int> liked = const [],
    List<int> marked = const [],
    this.listsMd5 = true,
    this.lookupBatchSize = 1,
  }) : posts = {...has, ...liked, ...marked},
       initialLikes = List.of(liked),
       likedPosts = [],
       marks = List.of(marked);

  /// Post IDs are the image number plus this, so they differ by site.
  int get _offset => id * 1000;

  @override
  final int id;
  @override
  final int lookupBatchSize;
  final bool listsMd5;

  /// Image numbers.
  final Set<int> posts;
  final List<int> initialLikes;
  final List<int> likedPosts;
  final List<int> marks;

  final requests = <String>[];
  Exception? Function(String request)? onRequest;

  void _log(String request) {
    requests.add(request);
    if (onRequest?.call(request) case final error?) throw error;
  }

  @override
  Duration get pace => const Duration(seconds: 1);

  SyncItem _item(int n) =>
      (postId: n + _offset, md5: listsMd5 ? _md5(n) : null);

  @override
  Future<List<SyncItem>> likes(int page) async {
    _log('likes $page');
    return initialLikes.skip((page - 1) * 2).take(2).map(_item).toList();
  }

  @override
  Future<List<SyncItem>> bookmarks() async => marks.map(_item).toList();

  @override
  Future<String?> md5Of(int postId) async {
    _log('md5 ${postId - _offset}');
    return _md5(postId - _offset);
  }

  @override
  Future<Map<String, Post>> findByMd5(List<String> md5s) async {
    final numbers = md5s.map((e) => int.parse(e, radix: 16));
    _log('find ${numbers.join(',')}');
    return {
      for (final n in numbers)
        if (posts.contains(n)) _md5(n): TestPost(id: n + _offset, md5: _md5(n)),
    };
  }

  @override
  Future<bool?> isLiked(Post post) async => null;

  @override
  Future<void> like(Post post) async {
    _log('like ${post.id - _offset}');
    likedPosts.add(post.id - _offset);
  }

  @override
  Future<void> bookmark(Post post) async => marks.add(post.id - _offset);
}

void main() {
  late _Clock clock;
  late SyncStore store;
  setUp(() {
    clock = _Clock();
    store = SyncStore(MemoryMiscDataStore());
  });

  const oneWay = SyncJob(
    from: 1,
    to: 2,
    bothWays: false,
    likes: true,
    bookmarks: true,
  );

  Future<SyncJob> run(
    SyncJob job,
    _FakeSite a,
    _FakeSite b, {
    void Function(SyncRunner runner)? onCreated,
  }) async {
    final runner = SyncRunner(
      job: job,
      sites: {a.id: a, b.id: b},
      store: store,
      onChanged: (_) {},
      now: clock.now,
      delay: clock.delay,
    );
    onCreated?.call(runner);
    await runner.run();
    return store.loadJob()!;
  }

  test('copies likes and bookmarks, and looks each image up once', () async {
    final a = _FakeSite(1, liked: [1, 2, 3, 4], marked: [1, 5]);
    final b = _FakeSite(2, has: {1, 5}, liked: [2]);

    final job = await run(oneWay, a, b);

    expect(job.status, SyncStatus.finished);
    expect(b.likedPosts, [1]);
    expect(b.marks, [1, 5]);
    expect(
      b.requests.where((e) => e.startsWith('find')),
      ['find 1', 'find 3', 'find 4', 'find 5'],
    );
    expect(
      job.counts,
      const SyncCounts(liked: 1, bookmarked: 2, alreadyThere: 1, missing: 2),
    );
  });

  test('looks up many images at once where the site can', () async {
    final a = _FakeSite(1, liked: [1, 2, 3, 4, 5]);
    final b = _FakeSite(2, has: {1, 2, 3, 4, 5}, lookupBatchSize: 3);

    await run(oneWay, a, b);

    expect(b.likedPosts, [1, 2, 3, 4, 5]);
    expect(
      b.requests.where((e) => e.startsWith('find')),
      ['find 1,2,3', 'find 4,5'],
    );
  });

  test('continues from the same place after stopping anywhere', () async {
    Future<(_FakeSite, _FakeSite)> sync({required bool interrupted}) async {
      store = SyncStore(MemoryMiscDataStore());
      final a = _FakeSite(
        1,
        liked: [1, 2, 3, 4, 5],
        marked: [2, 6],
        listsMd5: false,
      );
      final b = _FakeSite(2, has: {1, 2, 4, 5, 6}, lookupBatchSize: 2);
      SyncJob? job = oneWay;
      for (var runs = 0; job!.status != SyncStatus.finished; runs++) {
        expect(runs, lessThan(100));
        job = await run(
          job.copyWith(status: SyncStatus.running),
          a,
          b,
          onCreated: (runner) {
            if (!interrupted) return;
            // Every run is cut off during its third request.
            var left = 3;
            Exception? stop(String _) {
              if (--left <= 0) runner.stop();
              return null;
            }

            a.onRequest = stop;
            b.onRequest = stop;
          },
        );
      }
      return (a, b);
    }

    final (_, expected) = await sync(interrupted: false);
    final (a, b) = await sync(interrupted: true);

    expect(b.likedPosts, expected.likedPosts);
    expect(b.likedPosts, [1, 2, 4, 5]);
    expect(b.marks, [2, 6]);
    // The slow MD5 requests are never repeated.
    final md5s = a.requests.where((e) => e.startsWith('md5')).toList();
    expect(md5s.toSet(), hasLength(md5s.length));
  });

  test('waits out rate limits, then goes slower', () async {
    final a = _FakeSite(1, liked: [1, 2]);
    final b = _FakeSite(2, has: {1, 2});
    var limited = 2;
    b.onRequest = (request) => request == 'like 1' && limited-- > 0
        ? const SyncFailure(SyncFailureReason.rateLimited)
        : null;

    final job = await run(oneWay, a, b);

    expect(job.status, SyncStatus.finished);
    expect(b.likedPosts, [1, 2]);
    expect(
      clock.waits,
      containsAllInOrder(const [
        Duration(minutes: 1),
        Duration(minutes: 2),
        Duration(seconds: 4),
      ]),
    );
    expect(job.slowdowns, {2: 2});
  });

  test('waits as long as the site asks, even after a restart', () async {
    final a = _FakeSite(1, liked: [1]);
    final b = _FakeSite(2, has: {1});
    late SyncRunner runner;
    b.onRequest = (request) {
      if (!request.startsWith('like ')) return null;
      runner.stop();
      return const SyncFailure(
        SyncFailureReason.rateLimited,
        retryAfter: Duration(hours: 1),
      );
    };

    final stopped = await run(oneWay, a, b, onCreated: (r) => runner = r);
    expect(stopped.status, SyncStatus.paused);
    expect(b.likedPosts, isEmpty);

    b.onRequest = null;
    clock.waits.clear();
    final job = await run(
      stopped.copyWith(status: SyncStatus.waiting),
      a,
      b,
    );
    expect(clock.waits.first, greaterThan(const Duration(minutes: 59)));
    expect(job.status, SyncStatus.finished);
    expect(b.likedPosts, [1]);
  });

  test('pauses instead of hammering a site that stays down', () async {
    final a = _FakeSite(1, liked: [1]);
    final b = _FakeSite(2, has: {1})
      ..onRequest = (_) => const SyncFailure(SyncFailureReason.unavailable);

    final job = await run(oneWay, a, b);

    expect(job.pause, SyncPause.siteTrouble);
    expect(job.troubleSite, 2);
    expect(b.requests, hasLength(7));
  });

  test('pauses when the login fails or likes keep being refused', () async {
    final a = _FakeSite(1, liked: [1, 2, 3, 4, 5, 6]);
    final b = _FakeSite(2, has: {1, 2, 3, 4, 5, 6});
    b.onRequest = (request) => request.startsWith('like ')
        ? const SyncFailure(SyncFailureReason.rejected)
        : null;

    final refused = await run(oneWay, a, b);
    expect(refused.pause, SyncPause.likesRefused);
    expect(refused.position, 4);

    b.onRequest = (_) => const SyncFailure(SyncFailureReason.unauthorized);
    final job = await run(oneWay, a, b);
    expect(job.pause, SyncPause.unauthorized);
  });

  test('copies both ways without copying anything back', () async {
    final a = _FakeSite(1, has: {3}, liked: [1, 2], listsMd5: false);
    final b = _FakeSite(2, has: {1}, liked: [2, 3]);

    final job = await run(
      const SyncJob(
        from: 1,
        to: 2,
        bothWays: true,
        likes: true,
        bookmarks: false,
      ),
      a,
      b,
    );

    expect(job.status, SyncStatus.finished);
    expect(b.likedPosts, [1]);
    expect(a.likedPosts, [3]);
  });

  test('checks an empty page twice before trusting it', () async {
    final a = _FakeSite(1, liked: [1, 2, 3]);
    final b = _FakeSite(2, has: {1, 2, 3});
    final original = List.of(a.initialLikes);
    a.onRequest = (request) {
      final glitch =
          request == 'likes 2' &&
          a.requests.where((e) => e == request).length == 1;
      a.initialLikes
        ..clear()
        ..addAll(glitch ? const [] : original);
      return null;
    };

    await run(oneWay, a, b);

    expect(b.likedPosts, [1, 2, 3]);
  });

  test('a later sync skips what is known and only copies new likes', () async {
    final a = _FakeSite(1, liked: [1, 2], listsMd5: false);
    final b = _FakeSite(2, has: {1, 3});
    await run(oneWay, a, b);

    a.initialLikes.insert(0, 3);
    b.initialLikes.addAll(b.likedPosts);
    a.requests.clear();
    b.requests.clear();
    b.likedPosts.clear();
    await run(oneWay, a, b);

    expect(a.requests.where((e) => e.startsWith('md5')), ['md5 3']);
    expect(b.requests.where((e) => !e.startsWith('likes')), [
      'find 3',
      'like 3',
    ]);
  });

  test('tells rate limits and login problems apart', () {
    SyncFailureReason reasonOf(int? status) => toSyncFailure(
      ServerError(httpStatusCode: status, message: ''),
    ).reason;

    expect(reasonOf(429), SyncFailureReason.rateLimited);
    expect(reasonOf(401), SyncFailureReason.unauthorized);
    expect(reasonOf(422), SyncFailureReason.rejected);
    expect(reasonOf(503), SyncFailureReason.unavailable);
  });
}
