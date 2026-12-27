// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/search/local/types.dart';

void main() {
  const items = {
    1: {'hatsune_miku', 'solo', 'cat'},
    2: {'hatsune miku', 'cat_ears'},
    3: {'Solo', 'dog'},
  };

  List<int> find(String query) {
    final matcher = TagMatcher.parse(query, among: items.values);
    return [
      for (final MapEntry(:key, :value) in items.entries)
        if (matcher.matches(value)) key,
    ];
  }

  test('finds items by their tags', () {
    expect(find(''), [1, 2, 3]);
    expect(find('solo'), [1, 3]);
    expect(find('SOLO  hatsune_miku '), [1]);
    // A part, unless there is a tag with that name.
    expect(find('hatsune'), [1, 2]);
    expect(find('cat'), [1]);
    expect(find('-cat'), [2, 3]);
    expect(find('hatsune -solo'), [2]);
    expect(find('-hatsune'), [3]);
    expect(find('bird'), isEmpty);
    expect(find('-'), [1, 2, 3]);
  });

  test('completes the tag that is being typed', () {
    expect(lastTagOf('cat -Do'), 'do');
    expect(lastTagOf('cat '), '');
    expect(completeLastTag('', 'cat'), 'cat ');
    expect(completeLastTag('ca', 'cat'), 'cat ');
    expect(completeLastTag('cat -do', 'dog'), 'cat -dog ');
    expect(completeLastTag('cat ', 'dog'), 'cat dog ');
  });
}
