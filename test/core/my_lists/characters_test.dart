// Package imports:
import 'package:booru_clients/danbooru.dart';
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/boorus/danbooru/danbooru_repository.dart';

void main() {
  test('leaves out characters from elsewhere', () {
    Map<String, Object?> item(String name, double overlap, double frequency) =>
        {
          'tag': {'id': 1, 'name': name, 'post_count': 10, 'category': 4},
          'overlap_coefficient': overlap,
          'frequency': frequency,
        };
    final related = RelatedTagDto.fromJson({
      'query': 'fate/zero',
      'related_tags': [
        // Known from more than this series, but in much of it.
        item('saber', 0.2, 0.2),
        item('rare_character', 0.98, 0.001),
        item('hatsune_miku', 0.01, 0.01),
      ],
    });

    expect(charactersOf(related).map((e) => e.name), [
      'saber',
      'rare_character',
    ]);
    expect(charactersOf(RelatedTagDto()), isEmpty);
  });
}
