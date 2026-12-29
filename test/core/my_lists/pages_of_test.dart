// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/my_lists/providers.dart';

void main() {
  test('opens the page of a title, or finds it by name', () {
    List<(String, bool)> pages(ListTitle title) => [
      for (final page in pagesOf(title)) ('${page.uri}', page.exact),
    ];

    expect(
      pages(const ListTitle('AoT', source: 'anilist:a:b', sourceId: '16498')),
      [('https://anilist.co/anime/16498', true)],
    );
    expect(pages(const ListTitle('AoT', source: 'mal:a', sourceId: '1')), [
      ('https://myanimelist.net/anime/1', true),
      ('https://anilist.co/search/anime?search=AoT', false),
    ]);
    expect(pages(const ListTitle('Oshi no Ko & more')), [
      (
        'https://anilist.co/search/anime?search=Oshi%20no%20Ko%20%26%20more',
        false,
      ),
    ]);
  });
}
