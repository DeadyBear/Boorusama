import 'package:boorusama/core/my_lists/src/picture_finder.dart';
import 'package:boorusama/core/my_lists/src/picture_settings.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fakes/test_post.dart';

TestPost _post(int id, {Set<String> tags = const {}, String url = 'x'}) =>
    TestPost(id: id, tags: tags, thumbnailImageUrl: url);

Post? _choose(List<Post> posts, PictureSettings settings) => bestPicture(
  picturesIn(
    posts,
    settings,
    wasFiltered: false,
    hasSensitiveRating: true,
  ),
  settings,
);

void main() {
  test('prefers a picture of a single character', () {
    final group = _post(1);
    final solo = _post(2, tags: {'solo'});

    expect(_choose([group, solo], const PictureSettings())?.id, 2);
    expect(_choose([group], const PictureSettings())?.id, 1);
    expect(_choose([_post(3, url: '')], const PictureSettings()), isNull);
  });

  test('leaves out other ratings', () {
    const explicit = PictureSettings(ratings: {Rating.explicit});
    const sensitive = PictureSettings(ratings: {Rating.sensitive});

    // Test posts are general.
    expect(_choose([_post(1)], explicit), isNull);
    expect(_choose([_post(1)], sensitive), isNull);
    // Safe is both on sites with three ratings.
    expect(
      picturesIn(
        [_post(1)],
        sensitive,
        wasFiltered: true,
        hasSensitiveRating: false,
      ),
      isNotEmpty,
    );
  });

  test('puts the tag in a query of the user', () {
    String search(String query) =>
        PictureSettings(query: query).queryFor('levi');

    expect(search('{tag} solo'), 'levi solo');
    expect(search('solo {tag}_(cosplay)'), 'solo levi_(cosplay)');
    expect(search(' solo '), 'levi solo');
    expect(search(''), 'levi');
  });

  test('settings survive saving, and broken ones are the default', () {
    const settings = PictureSettings(
      siteId: 3,
      sort: PictureSort.random,
      limit: 100,
      ratings: {Rating.general, Rating.explicit},
      usesQuery: true,
      query: '{tag} solo',
    );

    expect(PictureSettings.decode(settings.encode()), settings);
    for (final broken in [
      null,
      'nope',
      '[]',
      '{"limit": 7, "sort": "x", "ratings": [], "siteId": "a"}',
    ]) {
      expect(PictureSettings.decode(broken), const PictureSettings());
    }
  });
}
