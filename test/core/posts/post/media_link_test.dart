// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/posts/post/types.dart';

void main() {
  const file = 'https://v.sankakucomplex.com/data/ab/cd/abcd.jpg';

  test('knows when a signed link stopped working', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000);
    bool expired(String url) => isExpiredMediaLink(url, now: now);

    expect(expired('$file?e=1699999999&m=x&expires=1699999999&token=y'), true);
    expect(expired('$file?expires=1699999999'), true);
    // About to.
    expect(expired('$file?e=1700000030&m=x'), true);
    expect(expired('$file?e=1700003600&m=x'), false);
    expect(expired(file), false);
    expect(expired('https://example.com/a.jpg?e=1'), false);
    expect(expired(''), false);
  });

  test('tells links to the same file from others', () {
    expect(stableMediaLink('$file?e=1&m=x'), stableMediaLink('$file?e=2&m=y'));

    const md5 = 'dcb5c0ce9ec0bf74a6930608985f4719';
    const root = 'https://realbooru.com';
    expect(
      {
        stableMediaLink('$root/images/dc/b5/$md5.jpg'),
        stableMediaLink('$root/images/dc/b5/$md5.jpeg'),
        stableMediaLink('$root//images/dc/b5/$md5.mp4'),
        stableMediaLink('$root/thumbnails/dc/b5/thumbnail_$md5.jpg'),
      },
      hasLength(1),
    );

    const other = 'https://example.com/a.jpg?id=1';
    expect(stableMediaLink(other), other);
  });
}
