// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'following_page.dart';
import 'suggested_artists_page.dart';

const _kFollowingPath = '/following';
const _kSuggestionsPath = '/following/suggestions';

final followingRoutes = GoRoute(
  path: 'following',
  name: _kFollowingPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const FollowingPage(),
  ),
  routes: [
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

void goToSuggestedArtistsPage(WidgetRef ref) {
  ref.router.push(_kSuggestionsPath);
}
