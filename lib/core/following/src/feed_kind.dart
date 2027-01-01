// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../my_lists/providers.dart';
import 'followed_artists.dart';

/// Whose new posts a feed lists.
enum FeedKind {
  artists,

  /// The user's favorite titles and characters.
  favorites,
}

/// Those a feed is about. Favorites are searched for just like artists.
final feedMembersProvider = Provider.family<List<FollowedArtist>, FeedKind>(
  (ref, kind) => switch (kind) {
    FeedKind.artists => ref.watch(followedArtistsProvider),
    FeedKind.favorites => [
      for (final tag in ref.watch(_favoriteNamesProvider).keys)
        FollowedArtist(tag),
    ],
  },
);

/// Names of the favorites by tag. Characters come first, as there are usually
/// fewer posts of them.
final _favoriteNamesProvider = Provider<Map<String, String>>((ref) {
  final favorites = ref.watch(listFavoritesProvider);

  return {
    for (final kind in [FavoriteKind.characters, FavoriteKind.titles])
      for (final favorite in favorites[kind]!)
        normalizeArtist(favorite.tag): favorite.name,
  };
});

/// What to call a member of a feed.
final feedMemberNameProvider = Provider.family<String, (FeedKind, String)>((
  ref,
  member,
) {
  final (kind, tag) = member;
  final name = switch (kind) {
    FeedKind.artists => null,
    FeedKind.favorites => ref.watch(_favoriteNamesProvider)[tag],
  };
  return name ?? tag.replaceAll('_', ' ');
});
