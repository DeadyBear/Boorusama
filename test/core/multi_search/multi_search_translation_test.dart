// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/multi_search/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';

import '../../support/fakes/test_post.dart';

const _danbooru = {'rating', 'order', 'is', 'age', 'score', 'id', 'source'};
const _gelbooru = {'rating', 'sort', 'score', 'id'};
const _rule34 = {'rating', 'sort', 'score'};
const _sankaku = {'rating', 'order', 'score', 'id'};

void main() {
  TranslatedQuery translate(
    SearchDialect? dialect,
    String query, {
    List<TagNames> tagNames = const [],
  }) => QueryTranslator(
    dialect: dialect,
    site: dialect?.name ?? 'else',
    knownMetatags: {
      ..._danbooru,
      ..._gelbooru,
      ..._rule34,
      ...SearchDialect.sankaku.otherMetatags,
    },
    siteMetatags: switch (dialect) {
      SearchDialect.gelbooru => _gelbooru,
      SearchDialect.gelbooruV2 => _rule34,
      SearchDialect.sankaku => _sankaku,
      _ => _danbooru,
    },
    tagNames: tagNames,
  ).translate(query.split(' '));

  /// The search on Danbooru, Gelbooru and Rule34.
  List<String> everywhere(String query) => [
    for (final dialect in [
      SearchDialect.danbooru,
      SearchDialect.gelbooru,
      SearchDialect.gelbooruV2,
    ])
      translate(dialect, query).tags.join(' '),
  ];

  for (final (query, expected) in const [
    ('cat -dog', ['cat -dog', 'cat -dog', 'cat -dog']),
    // Only filters have a colon that matters.
    ('re:zero :d', ['re:zero :d', 're:zero :d', 're:zero :d']),
    ('order:score', ['order:score', 'sort:score:desc', 'sort:score:desc']),
    ('sort:score', ['order:score', 'sort:score', 'sort:score']),
    ('sort:score:asc', ['order:score_asc', 'sort:score:asc', 'sort:score:asc']),
    ('order:id', ['order:id', 'sort:id:asc', 'sort:id:asc']),
    ('order:id_desc', ['order:id_desc', 'sort:id:desc', 'sort:id:desc']),
    ('sort:id', ['order:id_desc', 'sort:id', 'sort:id']),
    (
      'order:change',
      ['order:change', 'sort:updated:desc', 'sort:updated:desc'],
    ),
    ('sort:random:5', ['order:random', 'sort:random:5', 'sort:random:5']),
    ('order:rank', ['order:rank', '', '']),
    ('sort:width:asc', ['', 'sort:width:asc', 'sort:width:asc']),
    ('rating:e', ['rating:e', 'rating:explicit', 'rating:explicit']),
    ('rating:g', ['rating:g', 'rating:general', 'rating:safe']),
    ('rating:safe', ['rating:g,s', '-rating:explicit', 'rating:safe']),
    ('-rating:e', ['-rating:e', '-rating:explicit', '-rating:explicit']),
    ('-rating:s', ['-rating:s', '-rating:sensitive', '-rating:safe']),
    ('rating:q,e', ['rating:q,e', '-rating:sensitive', '-rating:safe']),
    ('is:nsfw', ['is:nsfw', '-rating:sensitive', '-rating:safe']),
    ('-rating:e -rating:q', ['rating:g,s', '-rating:explicit', 'rating:safe']),
    ('score:10..', ['score:10..', 'score:>=10', 'score:>=10']),
    ('score:..10', ['score:..10', 'score:<=10', 'score:<=10']),
    ('score:10..20', ['score:10..20', 'score:>=10', 'score:>=10']),
    ('score:>=10', ['score:>=10', 'score:>=10', 'score:>=10']),
    ('cat age:<1w', ['cat age:<1w', 'cat', 'cat']),
    ('is:parent', ['is:parent', '', '']),
    ('source:a*', ['source:a*', 'source:a*', 'source:a*']),
  ]) {
    test('translates $query', () => expect(everywhere(query), expected));
  }

  test('says what was left out', () {
    final result = translate(SearchDialect.gelbooru, 'cat -age:<1w order:rank');
    expect(result.tags, ['cat']);
    expect(result.skipped, ['-age:<1w', 'order:rank']);
  });

  test('checks what a site cannot be asked for', () {
    final sfw = translate(SearchDialect.gelbooru, 'is:sfw');
    expect(sfw.ratings, {Rating.general, Rating.sensitive});
    expect(sfw.accepts(TestPost(id: 1)), isTrue);
    final nsfw = translate(SearchDialect.gelbooru, 'is:nsfw');
    expect(nsfw.accepts(TestPost(id: 1)), isFalse);

    // Test posts have a score of 10.
    bool finds(String query) =>
        translate(SearchDialect.gelbooru, query).accepts(TestPost(id: 1));
    expect(finds('score:5..10'), isTrue);
    expect(finds('score:5...10'), isFalse);
    expect(finds('score:5..9'), isFalse);
  });

  test('uses the name of a tag on each site', () {
    const names = [
      {'danbooru': 'saber_(fate)', 'gelbooruV2': 'saber'},
    ];
    String on(SearchDialect dialect, String query) =>
        translate(dialect, query, tagNames: names).tags.join(' ');

    expect(on(SearchDialect.gelbooruV2, 'saber_(fate) cat'), 'saber cat');
    expect(on(SearchDialect.danbooru, '-Saber'), '-saber_(fate)');
    // Gelbooru has no name of its own in the list.
    expect(on(SearchDialect.gelbooru, 'saber'), 'saber');
  });

  test('leaves the filters of unknown sites alone', () {
    expect(translate(null, 'order:score rating:e').tags, [
      'order:score',
      'rating:e',
    ]);
  });

  for (final (query, expected) in const [
    ('sort:score', 'order:score'),
    ('sort:score:asc', 'order:score_asc'),
    ('sort:id', 'order:id_desc'),
    ('order:popular', 'order:popular'),
    ('sort:updated', ''),
    ('rating:g', 'rating:safe'),
    ('rating:s', 'rating:safe'),
    ('rating:q,e', '-rating:safe'),
    ('is:sfw', 'rating:safe'),
    ('score:10..20', 'score:>=10'),
    // The posts can't be checked, as their numbers are made up.
    ('id:10..20', 'id:10..20'),
    ('threshold:4', 'threshold:4'),
    ('age:<1w', ''),
  ]) {
    test(
      'translates $query for Sankaku',
      () => expect(
        translate(SearchDialect.sankaku, query).tags.join(' '),
        expected,
      ),
    );
  }

  test('keeps what only Sankaku has away from other sites', () {
    expect(translate(SearchDialect.danbooru, 'cat threshold:4').skipped, [
      'threshold:4',
    ]);
  });
}
