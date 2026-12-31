// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import 'my_lists.dart';
import 'title_names.dart';

const kListFavoritesKey = 'my_lists_favorites';

enum FavoriteKind { titles, characters }

/// A title or character the user wants to get back to quickly.
class ListFavorite extends Equatable {
  const ListFavorite({required this.name, required this.tag});

  /// Named after the title in the user's lists that has the tag, if there is
  /// one.
  factory ListFavorite.ofTitleTag(String tag, MyLists lists) => ListFavorite(
    name:
        lists.lists
            .expand((e) => e.counted)
            .firstWhereOrNull((e) => e.tags?.contains(tag) ?? false)
            ?.name ??
        tag.replaceAll('_', ' '),
    tag: tag,
  );

  ListFavorite.character(this.tag) : name = tag.replaceAll('_', ' ');

  final String name;
  final String tag;

  @override
  List<Object?> get props => [name, tag];
}

typedef ListFavorites = Map<FavoriteKind, List<ListFavorite>>;

final listFavoritesProvider =
    NotifierProvider<ListFavoritesNotifier, ListFavorites>(
      ListFavoritesNotifier.new,
    );

/// Kept apart from the lists, so they stay when a list changes or goes.
class ListFavoritesNotifier extends Notifier<ListFavorites> {
  @override
  ListFavorites build() {
    final saved = ref.watch(miscDataStoreProvider).get(kListFavoritesKey);
    Object? json;
    try {
      json = saved == null ? null : jsonDecode(saved);
    } on FormatException {
      // Starts over.
    }

    return {
      for (final kind in FavoriteKind.values)
        kind: [
          if (json case final Map json)
            if (json[kind.name] case final List favorites)
              for (final favorite in favorites)
                if (favorite case {
                  'name': final String name,
                  'tag': final String tag,
                })
                  ListFavorite(name: name, tag: tag),
        ],
    };
  }

  Future<void> set(
    FavoriteKind kind,
    ListFavorite favorite, {
    required bool isFavorite,
  }) {
    final others = state[kind]!.where((e) => e.tag != favorite.tag);
    state = {
      ...state,
      kind: [
        ...others,
        if (isFavorite) favorite,
      ].sortedBy((e) => titleKey(e.name)),
    };
    return ref
        .read(miscDataStoreProvider)
        .put(
          kListFavoritesKey,
          jsonEncode({
            for (final MapEntry(:key, :value) in state.entries)
              key.name: [
                for (final e in value) {'name': e.name, 'tag': e.tag},
              ],
          }),
        );
  }
}

/// Whether a tag is a favorite.
final isListFavoriteProvider = Provider.autoDispose
    .family<bool, (FavoriteKind, String)>((ref, id) {
      final (kind, tag) = id;
      return ref.watch(
        listFavoritesProvider.select((e) => e[kind]!.any((e) => e.tag == tag)),
      );
    });
