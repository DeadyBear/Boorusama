// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/following/types.dart';
import 'package:boorusama/core/multi_search/types.dart';
import 'package:boorusama/core/posts/post/types.dart';

import '../../support/fakes/test_post.dart';

const _md5 = '0cc175b9c0f1b6a831c399e269772661';

BooruConfig _site(int id) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.danbooru,
    url: 'https://site$id.test/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': id,
  'name': 'Site $id',
});

final class _Post extends SimplePost implements ChangedAt {
  _Post(int id, String artist, {int? day, String md5 = ''})
    : this._(TestPost(id: id, tags: {artist}, md5: md5), day);

  _Post._(TestPost post, int? day)
    : changedAt = day != null ? DateTime(2026, 1, day) : null,
      super(
        id: post.id,
        tags: post.tags,
        md5: post.md5,
        thumbnailImageUrl: '',
        sampleImageUrl: '',
        originalImageUrl: '',
        rating: post.rating,
        hasComment: false,
        isTranslated: false,
        hasParentOrChildren: false,
        source: post.source,
        score: 0,
        duration: 0,
        fileSize: 0,
        format: '.jpg',
        hasSound: null,
        height: 1,
        width: 1,
        videoThumbnailUrl: '',
        videoUrl: '',
        uploaderId: null,
        metadata: null,
        createdAt: null,
        parentId: null,
        downvotes: null,
        uploaderName: null,
      );

  @override
  final DateTime? changedAt;
}

void main() {
  final requests = <(int, String, int)>[];
  setUp(requests.clear);

  FollowingSession session(
    Map<int, List<List<String>>> sources,
    Object? Function(int site, List<String> artists, int page) answer, {
    Map<String, int> seen = const {},
    void Function(Map<String, int>)? onSeen,
  }) {
    final result = FollowingSession(
      sources: [
        for (final MapEntry(:key, :value) in sources.entries)
          (site: _site(key), groups: value),
      ],
      seen: seen,
      onSeen: onSeen,
      pause: Duration.zero,
      fetcher: (site, artists, page) => TaskEither(() async {
        requests.add((site.id, artists.join(' '), page));
        return switch (answer(site.id, artists, page)) {
          final List<Post> posts => Either.of(testPostResult(posts)),
          final BooruError error => Either.left(error),
          _ => Either.of(testPostResult(const [])),
        };
      }),
    );
    addTearDown(result.dispose);
    return result;
  }

  Future<List<int>> load(FollowingSession s, int page) async => [
    for (final post in (await s.fetch(page).run()).fold(
      (e) => throw e,
      (r) => r.posts,
    ))
      post.primary.post.id,
  ];

  ServerError refused(int code) =>
      ServerError(httpStatusCode: code, message: '');

  test('lists every search together, newest first', () async {
    final s = session(
      {
        1: [
          ['a'],
          ['b'],
        ],
        2: [
          ['a', 'b'],
        ],
      },
      (site, artists, page) => switch ((site, artists.first, page)) {
        (1, 'a', 1) => [_Post(9, 'a', day: 9), _Post(4, 'a', day: 4)],
        (1, 'a', 2) => [_Post(1, 'a', day: 1)],
        (1, 'b', 1) => [_Post(7, 'b', day: 7), _Post(3, 'b', day: 3)],
        // An old post that was edited doesn't jump ahead.
        (2, _, 1) => [_Post(60, 'a', day: 6), _Post(20, 'b', day: 30)],
        _ => null,
      },
    );

    final ids = await load(s, 1);
    expect(ids.where((e) => e != 20), [9, 7, 60, 4, 3, 1]);
    expect(ids.indexOf(20), greaterThan(ids.indexOf(60)));
    expect(await load(s, 2), isEmpty);
  });

  test('lists an image once', () async {
    final s = session(
      {
        1: [
          ['a'],
        ],
        2: [
          ['a'],
        ],
      },
      (site, _, page) =>
          page == 1 ? [_Post(site, 'a', day: 1, md5: _md5)] : null,
    );

    expect(await load(s, 1), hasLength(1));
    expect(s.posts.single.copies.all, hasLength(2));
  });

  test('asks for fewer artists when a site turns the search down', () async {
    final s = session(
      {
        1: [
          ['a', 'b', 'c', 'd'],
        ],
        2: [
          ['a', 'b'],
        ],
      },
      (site, artists, page) {
        if (page > 1) return null;
        if (site == 1 && artists.length > 1) return refused(422);
        // This one answers with something else entirely.
        if (site == 2 && artists.length > 1) return [_Post(99, 'x', day: 9)];
        final n = 'abcd'.indexOf(artists.single) + 1;
        return [_Post(site * 10 + n, artists.single, day: n)];
      },
    );

    expect((await load(s, 1)).toSet(), {11, 12, 13, 14, 21, 22});
    expect(s.failedSites.value, isEmpty);
  });

  test('keeps going without a site that fails, and tries it again', () async {
    var down = true;
    Map<String, int>? reported;
    final s = session(
      {
        1: [
          ['a', 'b'],
        ],
        2: [
          ['a'],
        ],
      },
      (site, artists, page) => switch (site) {
        1 when down => refused(429),
        1 => page == 1 ? [_Post(5, 'a', day: 1)] : null,
        _ => page == 1 ? [_Post(8, 'a', day: 2)] : null,
      },
      seen: {'site1.test': 3},
      onSeen: (e) => reported = e,
    );

    expect(await load(s, 1), [8]);
    expect(s.failedSites.value, {'Site 1'});
    // Its posts are still new the next time.
    expect(reported, {'site1.test': 3, 'site2.test': 8});
    // Too many requests isn't solved by sending more.
    expect(requests.where((e) => e.$1 == 1), hasLength(1));

    down = false;
    expect(await load(s, 2), [5]);
  });

  test('knows which posts are new', () async {
    Map<String, int>? reported;
    final s = session(
      {
        1: [
          ['a'],
        ],
        2: [
          ['a'],
        ],
      },
      (site, _, page) =>
          page == 1 ? [_Post(12, 'a', day: 2), _Post(10, 'a', day: 1)] : null,
      seen: {'site1.test': 10},
      onSeen: (e) => reported = e,
    );
    await load(s, 1);

    // The second site was never opened before.
    expect(
      [
        for (final post in s.posts)
          if (s.isNew(post)) (post.primary.site.id, post.primary.post.id),
      ],
      [(1, 12)],
    );
    expect(s.newCount.value, 1);
    expect(reported, {'site1.test': 12, 'site2.test': 12});
  });

  test('searches what is loaded, and loads more if that is not much', () async {
    // Every page has one post that fits, up to page 10.
    final s = session(
      {
        1: [
          ['a'],
        ],
      },
      (site, artists, page) => [
        if (page <= 10) ...[
          _Post(1000 - page * 50, 'red_hat'),
          for (var i = 1; i < 40; i++) _Post(1000 - page * 50 - i, 'other'),
        ],
      ],
    );
    expect(await load(s, 1), hasLength(40));
    expect(requests, hasLength(1));

    s.search('hat');
    expect(await load(s, 1), [950, 900, 850, 800]);
    expect(requests, hasLength(4));
    expect(s.searchStatus.value, (
      found: 4,
      loaded: 160,
      searching: false,
      ended: false,
    ));
    // Scrolling goes on.
    expect(await load(s, 2), [750]);

    s.searchFurther();
    expect(await load(s, 1), hasLength(8));

    // The other posts are still there.
    requests.clear();
    s.search('');
    expect(await load(s, 1), hasLength(320));
    expect(requests, isEmpty);
    expect(s.searchStatus.value, isNull);

    s.search('nothing');
    expect(await load(s, 1), isEmpty);
    expect(s.searchStatus.value?.ended, isTrue);

    // Pulling down gets new posts, and keeps the search.
    s.search('-other');
    await load(s, 1);
    requests.clear();
    expect(await load(s, 1), hasLength(3));
    expect(requests.first, (1, 'a', 1));
  });

  test('writes searches for any of several artists', () {
    List<String> on(SearchDialect? dialect) =>
        anyArtistTags(dialect, ['a', 'b_(c)']);

    expect(on(SearchDialect.gelbooru), ['{a ~ b_(c)}']);
    expect(on(SearchDialect.gelbooruV2), ['( a ~ b_(c) )']);
    expect(on(SearchDialect.danbooru), ['~a', '~b_(c)']);
    expect(anyArtistTags(SearchDialect.gelbooru, ['a']), ['a']);
  });
}
