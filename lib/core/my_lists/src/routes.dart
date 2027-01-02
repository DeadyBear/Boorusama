// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../router.dart';
import 'backloggd_page.dart';
import 'bookmark_stats_page.dart';
import 'list_favorites.dart';
import 'my_list_page.dart';
import 'my_lists_page.dart';
import 'my_lists_search_page.dart';
import 'picture_wall_page.dart';
import 'title_characters_page.dart';

const _kMyListsPath = '/my_lists';

final myListsRoutes = GoRoute(
  path: 'my_lists',
  name: _kMyListsPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (_, _) => const MyListsPage(),
  ),
  routes: [
    // Has to come before the lists, or it would be taken for one.
    GoRoute(
      path: 'characters',
      name: '$_kMyListsPath/characters',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, state) => TitleCharactersPage(
          title: ListFavorite(
            name: state.uri.queryParameters['name'] ?? '',
            tag: state.uri.queryParameters['tag'] ?? '',
          ),
        ),
      ),
    ),
    GoRoute(
      path: 'search',
      name: '$_kMyListsPath/search',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, _) => const MyListsSearchPage(),
      ),
    ),
    GoRoute(
      path: 'wall',
      name: '$_kMyListsPath/wall',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, state) => PictureWallPage(
          kind: FavoriteKind.values.firstWhere(
            (e) => e.name == state.uri.queryParameters['kind'],
            orElse: () => FavoriteKind.characters,
          ),
        ),
      ),
    ),
    GoRoute(
      path: 'stats',
      name: '$_kMyListsPath/stats',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, _) => const BookmarkStatsPage(),
      ),
    ),
    GoRoute(
      path: ':id',
      name: '$_kMyListsPath/:id',
      pageBuilder: genericMobilePageBuilder(
        builder: (_, state) =>
            MyListPage(id: int.tryParse(state.pathParameters['id'] ?? '') ?? 0),
      ),
      routes: [
        GoRoute(
          path: 'backloggd',
          name: '$_kMyListsPath/:id/backloggd',
          pageBuilder: genericMobilePageBuilder(
            builder: (_, state) => BackloggdPage(
              listId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
              user: state.uri.queryParameters['user'] ?? '',
            ),
          ),
        ),
      ],
    ),
  ],
);

void goToMyListsPage(WidgetRef ref) {
  ref.router.push(_kMyListsPath);
}

void goToMyListsSearchPage(WidgetRef ref) {
  ref.router.push('$_kMyListsPath/search');
}

void goToPictureWallPage(WidgetRef ref, FavoriteKind kind) {
  ref.router.push('$_kMyListsPath/wall?kind=${kind.name}');
}

void goToBookmarkStatsPage(WidgetRef ref) {
  ref.router.push('$_kMyListsPath/stats');
}

void goToMyListPage(WidgetRef ref, int id) {
  ref.router.push('$_kMyListsPath/$id');
}

void goToBackloggdPage(WidgetRef ref, int listId, {required String user}) {
  ref.router.push(
    Uri(
      path: '$_kMyListsPath/$listId/backloggd',
      queryParameters: {'user': user},
    ).toString(),
  );
}

void goToTitleCharactersPage(WidgetRef ref, ListFavorite title) {
  ref.router.push(
    Uri(
      path: '$_kMyListsPath/characters',
      queryParameters: {'name': title.name, 'tag': title.tag},
    ).toString(),
  );
}
