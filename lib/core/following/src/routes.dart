// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'feed_kind.dart';
import 'following_page.dart';
import 'suggested_artists_page.dart';

const _kFollowingPath = '/following';
const _kSuggestionsPath = '/following/suggestions';
const _kFavoritesPath = '/following/favorites';

final followingRoutes = GoRoute(
  path: 'following',
  name: _kFollowingPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const FollowingPage(),
  ),
  routes: [
    GoRoute(
      path: 'favorites',
      name: _kFavoritesPath,
      pageBuilder: genericMobilePageBuilder(
        builder: (_, _) => const FollowingPage(kind: FeedKind.favorites),
      ),
    ),
    GoRoute(
      path: 'suggestions',
      name: _kSuggestionsPath,
      pageBuilder: genericMobilePageBuilder(
        builder: (_, _) => const SuggestedArtistsPage(),
      ),
    ),
  ],
);

void goToFollowingPage(WidgetRef ref) {
  ref.router.push(_kFollowingPath);
}

void goToFavoritesFeedPage(WidgetRef ref) {
  ref.router.push(_kFavoritesPath);
}

void goToSuggestedArtistsPage(WidgetRef ref) {
  ref.router.push(_kSuggestionsPath);
}
