// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/bookmarks/src/providers/local_providers.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/posts/post/types.dart';

const _md5 = '0cc175b9c0f1b6a831c399e269772661';

Bookmark _bookmark(
  int id,
  String host, {
  String md5 = '',
  Set<String> tags = const {},
}) => Bookmark(
  id: id,
  booruId: 1,
  createdAt: DateTime(2026, 1, id),
  updatedAt: DateTime(2026, 1, id),
  thumbnailUrl: '',
  sampleUrl: '',
  originalUrl: 'https://$host/$id.jpg',
  sourceUrl: 'https://$host/posts/$id',
  width: 1,
  height: 1,
  md5: md5,
  tags: tags,
  realSourceUrl: null,
  format: null,
  imageUrlResolver: const DefaultImageUrlResolver(),
  postId: id,
  metadata: const {},
);

void main() {
  final bookmarks = [
    _bookmark(1, 'a.test', md5: _md5, tags: {'cat', 'solo'}),
    _bookmark(2, 'a.test', tags: {'dog'}),
    _bookmark(3, 'b.test', tags: {'dog'}),
    // Copied to the other site later.
    _bookmark(4, 'b.test', md5: _md5.toUpperCase(), tags: {'neko'}),
  ];

  List<List<int>> list({
    bool merge = true,
    String query = '',
    String? site,
    BookmarkSortType sort = BookmarkSortType.newest,
  }) => [
    for (final group in filterBookmarks(
      bookmarks: bookmarks,
      merge: merge,
      query: query,
      sortType: sort,
      selectedBooruUrl: site,
    ))
      [for (final bookmark in group) bookmark.id],
  ];

  test('lists an image once, where it was first bookmarked', () {
    // Images without an MD5 aren't taken for copies.
    expect(list(), [
      [3],
      [2],
      [1, 4],
    ]);
    expect(list(sort: BookmarkSortType.oldest).first, [1, 4]);
    expect(list(sort: BookmarkSortType.random), hasLength(3));
    expect(list(merge: false), [
      [4],
      [3],
      [2],
      [1],
    ]);
  });

  test('finds an image by the tags of any site', () {
    expect(list(query: 'cat neko'), [
      [1, 4],
    ]);
    expect(list(query: '-neko'), [
      [3],
      [2],
    ]);
    expect(list(merge: false, query: 'cat neko'), isEmpty);
  });

  test('only has the bookmarks of a chosen site', () {
    expect(list(site: 'b.test'), [
      [4],
      [3],
    ]);
  });
}
