// Package imports:
import 'package:booru_clients/danbooru.dart' hide TagCategory;
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/boorus/danbooru/danbooru_repository.dart';
import 'package:boorusama/core/my_lists/src/favorite_menu_tiles.dart';
import 'package:boorusama/core/my_lists/src/list_favorites.dart';
import 'package:boorusama/core/tags/categories/types.dart';

void main() {
  test('tags are only offered as what they are', () {
    expect(favoriteKindsOf(TagCategory.character()), {FavoriteKind.characters});
    expect(favoriteKindsOf(TagCategory.copyright()), {FavoriteKind.titles});
    expect(favoriteKindsOf(TagCategory.artist()), isEmpty);
    expect(favoriteKindsOf(TagCategory.general()), hasLength(2));
    expect(favoriteKindsOf(null), hasLength(2));
  });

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
