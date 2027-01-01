// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/routes.dart';
import 'character_picture.dart';
import 'list_favorites.dart';
import 'routes.dart';

const _kShown = 12;

/// Makes a title or character a favorite, or no longer one.
class FavoriteStarButton extends ConsumerWidget {
  const FavoriteStarButton({
    required this.kind,
    required this.favorite,
    super.key,
  });

  final FavoriteKind kind;
  final ListFavorite favorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists.favorites;
    final isFavorite = ref.watch(isListFavoriteProvider((kind, favorite.tag)));

    return IconButton(
      tooltip: isFavorite ? t.remove : t.add,
      onPressed: () => unawaited(
        ref
            .read(listFavoritesProvider.notifier)
            .set(kind, favorite, isFavorite: !isFavorite),
      ),
      icon: KurumiIcon(
        KurumiIcons.star,
        color: isFavorite
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).disabledColor,
      ),
    );
  }
}

/// The favorites of a kind. Titles open their characters, and characters are
/// searched for.
class FavoriteSection extends ConsumerStatefulWidget {
  const FavoriteSection({required this.kind, super.key});

  final FavoriteKind kind;

  @override
  ConsumerState<FavoriteSection> createState() => _FavoriteSectionState();
}

class _FavoriteSectionState extends ConsumerState<FavoriteSection> {
  var _all = false;

  void _open(ListFavorite favorite) => switch (widget.kind) {
    FavoriteKind.titles => goToTitleCharactersPage(ref, favorite),
    FavoriteKind.characters => goToMultiSearchPage(ref, query: favorite.tag),
  };

  void _remove(ListFavorite favorite) {
    final t = context.t.my_lists.favorites;
    final notifier = ref.read(listFavoritesProvider.notifier);
    unawaited(notifier.set(widget.kind, favorite, isFavorite: false));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(t.removed(name: favorite.name)),
          action: SnackBarAction(
            label: t.undo,
            onPressed: () => unawaited(
              notifier.set(widget.kind, favorite, isFavorite: true),
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.favorites;
    final theme = Theme.of(context);
    final favorites = ref.watch(
      listFavoritesProvider.select((e) => e[widget.kind]!),
    );
    final hidden = _all ? 0 : favorites.length - _kShown;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            switch (widget.kind) {
              FavoriteKind.titles => t.titles,
              FavoriteKind.characters => t.characters,
            },
            style: theme.textTheme.titleMedium,
          ),
          if (favorites.isEmpty)
            Text(
              switch (widget.kind) {
                FavoriteKind.titles => t.no_titles,
                FavoriteKind.characters => t.no_characters,
              },
              style: theme.textTheme.bodySmall,
            )
          else
            Wrap(
              spacing: 8,
              children: [
                for (final favorite
                    in hidden > 0 ? favorites.take(_kShown) : favorites)
                  InputChip(
                    avatar: widget.kind == FavoriteKind.characters
                        ? CharacterPicture(
                            key: ValueKey(favorite.tag),
                            tag: favorite.tag,
                            size: 24,
                          )
                        : null,
                    label: Text(favorite.name),
                    onPressed: () => _open(favorite),
                    onDeleted: () => _remove(favorite),
                  ),
                if (hidden > 0)
                  ActionChip(
                    label: Text(t.show_more(n: hidden)),
                    onPressed: () => setState(() => _all = true),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
