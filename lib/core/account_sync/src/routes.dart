// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'sync_page.dart';

final accountSyncRoutes = GoRoute(
  path: 'account_sync',
  name: '/account_sync',
  pageBuilder: genericMobilePageBuilder(
    builder: (context, state) => const SyncPage(),
  ),
);

void goToSyncPage(WidgetRef ref) {
  ref.router.push('/account_sync');
}
