// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'my_list_page.dart';
import 'my_lists_page.dart';

const _kMyListsPath = '/my_lists';

final myListsRoutes = GoRoute(
  path: 'my_lists',
  name: _kMyListsPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const MyListsPage(),
  ),
  routes: [
    GoRoute(
      path: ':id',
      name: '$_kMyListsPath/:id',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, state) =>
            MyListPage(id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),
    ),
  ],
);

void goToMyListsPage(WidgetRef ref) {
  ref.router.push(_kMyListsPath);
}

void goToMyListPage(WidgetRef ref, int id) {
  ref.router.push('$_kMyListsPath/$id');
}
