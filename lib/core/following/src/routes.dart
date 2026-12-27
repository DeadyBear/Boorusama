// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'following_page.dart';

const _kFollowingPath = '/following';

final followingRoutes = GoRoute(
  path: 'following',
  name: _kFollowingPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const FollowingPage(),
  ),
);

void goToFollowingPage(WidgetRef ref) {
  ref.router.push(_kFollowingPath);
}
