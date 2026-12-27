// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/errors/types.dart';
import 'package:boorusama/core/multi_search/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/search/queries/types.dart';

import '../../support/fakes/test_post.dart';

const _a = '0cc175b9c0f1b6a831c399e269772661';
const _b = '92eb5ffee6ae2fec3ad71c777531578f';

BooruConfig _site(int id) => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.danbooru,
    url: 'https://site$id.test/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': id,
  'name': 'Site $id',
});

TestPost _post(int id, [String md5 = '']) => TestPost(id: id, md5: md5);

void main() {
  final requests = <(int, int)>[];
  setUp(requests.clear);

  /// Pages of posts by site; a null page fails.
  MultiSearchSession session(Map<int, List<List<Post>?>> pages) {
    final result = MultiSearchSession(
      sites: [for (final id in pages.keys) _site(id)],
      fetcher: (site, page) => TaskEither(() async {
        requests.add((site.id, page));
        final all = pages[site.id]!;
        final posts = page > all.length ? const <Post>[] : all[page - 1];

        return posts == null
            ? Either.left(UnknownError(error: 'down', message: 'down'))
            : Either.of(testPostResult(posts));
      }),
    );
    addTearDown(result.dispose);
    return result;
  }

  Future<List<MultiSearchPost>> load(MultiSearchSession s, int page) async =>
      (await s.fetch(page).run()).fold((e) => throw e, (r) => r.posts);

  List<List<(int, int)>> copiesOf(List<MultiSearchPost> posts) => [
    for (final post in posts)
      [for (final copy in post.copies.all) (copy.site.id, copy.post.id)],
  ];

  test('alternates sites and merges images with the same MD5', () async {
    final s = session({
      1: [
        [_post(1, _a), _post(2)],
      ],
      2: [
        [_post(1), _post(9, _a.toUpperCase())],
      ],
    });

    final posts = await load(s, 1);

    expect(copiesOf(posts), [
      [(1, 1), (2, 9)],
      [(2, 1)],
      [(1, 2)],
    ]);
    expect(posts.map((e) => e.id).toSet(), hasLength(3));
  });

  test('merges copies that turn up on a later page', () async {
    final s = session({
      1: [
        [_post(1, _a)],
        [_post(2)],
      ],
      2: [
        [_post(5)],
        [_post(6, _a)],
      ],
    });

    final first = await load(s, 1);
    final second = await load(s, 2);

    expect(copiesOf(second), [
      [(1, 2)],
    ]);
    expect(copiesOf([first.first]), [
      [(1, 1), (2, 6)],
    ]);
  });

  test('skips pages that only hold known images', () async {
    final s = session({
      1: [
        [_post(1, _a)],
      ],
      2: [
        [_post(5, _b)],
        [_post(6, _a)],
        [_post(7)],
      ],
    });

    await load(s, 1);

    expect(copiesOf(await load(s, 2)), [
      [(2, 7)],
    ]);
    expect(await load(s, 3), isEmpty);
  });

  test('keeps going without a failing site, and retries it', () async {
    final s = session({
      1: [
        [_post(1)],
        [_post(2)],
      ],
      2: [null],
    });

    expect(copiesOf(await load(s, 1)), [
      [(1, 1)],
    ]);
    expect(s.statuses.value[2], MultiSearchSiteStatus.failed);

    await load(s, 2);
    expect(requests, [(1, 1), (2, 1), (1, 2), (2, 1)]);
  });

  test('fails when every site fails', () async {
    final s = session({
      1: [null],
      2: [null],
    });

    expect((await s.fetch(1).run()).isLeft(), isTrue);
  });

  test('ignores missing and malformed MD5s', () async {
    final s = session({
      1: [
        [_post(1), _post(2, 'none')],
      ],
      2: [
        [_post(1), _post(2, 'none')],
      ],
    });

    expect(await load(s, 1), hasLength(4));
  });

  test('uses spaces in tags only for sites that have them', () {
    expect(
      multiSearchTags(' long_hair  -solo ', const DefaultQueryLanguage()).list,
      ['long_hair', '-solo'],
    );
    expect(
      multiSearchTags('long_hair', const PlainTagQueryLanguage()).list,
      ['long hair'],
    );
  });

  test('goes on after a page where nothing is accepted', () async {
    final s = MultiSearchSession(
      sites: [_site(1)],
      accepts: (site, post) => post.id > 2,
      fetcher: (site, page) => TaskEither.right(
        testPostResult(switch (page) {
          1 => [_post(1), _post(2)],
          2 => [_post(3)],
          _ => [],
        }),
      ),
    );
    addTearDown(s.dispose);

    expect(copiesOf(await load(s, 1)), [
      [(1, 3)],
    ]);
    expect(await load(s, 2), isEmpty);
  });
}
