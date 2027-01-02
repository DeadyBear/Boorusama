// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../posts/post/types.dart';
import '../../tags/categories/types.dart';
import 'list_favorites.dart';
import 'my_lists.dart';
import 'picture_finder.dart';
import 'tag_picture.dart';
import 'title_names.dart';

/// What a tag can be a favorite as. Sites don't always know that a tag is a
/// title or a character, so only those known to be one of them are kept to it.
Set<FavoriteKind> favoriteKindsOf(TagCategory? category) => switch (category) {
  null => {...FavoriteKind.values},
  TagCategory(isArtist: true) => const {},
  _ when category.isNamed('character') => const {FavoriteKind.characters},
  _ when category.isNamed('copyright') => const {FavoriteKind.titles},
  _ => {...FavoriteKind.values},
};

extension on TagCategory {
  bool isNamed(String value) => name == value || originalName == value;
}

/// The post whose tags are shown, on the site it's from.
typedef TaggedPost = ({BooruConfigAuth auth, Post post});

/// Menu items that add [tag] to the favorites, or remove it from them.
/// One more uses [source] as its picture.
List<Widget> favoriteMenuTiles(
  BuildContext context,
  WidgetRef ref,
  String tag, {
  TagCategory? category,
  TaggedPost? source,
}) {
  final t = context.t.my_lists.favorites;
  final name = normalizeTag(tag);
  final kinds = favoriteKindsOf(category);

  return [
    if (source != null && kinds.isNotEmpty)
      KurumiContextMenuTile(
        title: context.t.my_lists.pictures.use_as,
        onTap: () {
          final picture = ref.read(pictureOfPostProvider)(
            source.auth,
            source.post,
          );
          final t = context.t.my_lists.pictures;
          if (picture == null) {
            Kurumi.showErrorToast(context, t.open_failed);
            return;
          }
          unawaited(
            ref.read(tagPicturesProvider.notifier).choose(name, picture),
          );
          Kurumi.showSuccessToast(
            context,
            t.used(name: name.replaceAll('_', ' ')),
          );
        },
      ),
    for (final kind in kinds)
      if (ref.read(isListFavoriteProvider((kind, name))) case final isFavorite)
        KurumiContextMenuTile(
          title: switch ((kind, isFavorite)) {
            (FavoriteKind.characters, false) => t.add_character,
            (FavoriteKind.characters, true) => t.remove_character,
            (FavoriteKind.titles, false) => t.add_title,
            (FavoriteKind.titles, true) => t.remove_title,
          },
          onTap: () {
            final favorite = switch (kind) {
              FavoriteKind.characters => ListFavorite.character(name),
              FavoriteKind.titles => ListFavorite.ofTitleTag(
                name,
                ref.read(myListsProvider),
              ),
            };
            unawaited(
              ref
                  .read(listFavoritesProvider.notifier)
                  .set(kind, favorite, isFavorite: !isFavorite),
            );
            Kurumi.showSuccessToast(
              context,
              isFavorite
                  ? t.removed(name: favorite.name)
                  : t.added(name: favorite.name),
            );
          },
        ),
  ];
}
