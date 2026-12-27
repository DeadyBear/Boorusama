// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'upstream_updates_page.dart';

const _kPath = '/upstream_updates';

final upstreamUpdatesRoutes = GoRoute(
  path: 'upstream_updates',
  name: _kPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const UpstreamUpdatesPage(),
  ),
);

void goToUpstreamUpdatesPage(WidgetRef ref) {
  ref.router.push(_kPath);
}
