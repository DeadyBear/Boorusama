// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:boorusama/core/posts/favorites/types.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  final cases = [
    (loggedIn: true, favorites: [101]),
    (loggedIn: false, favorites: <int>[]),
  ];

  for (final c in cases) {
    testWidgets(
      'downloading bookmarks the post and favorites it when logged in: ${c.loggedIn}',
      (tester) async {
        final service = MemoryDownloadService();
        final bookmarks = MemoryBookmarkRepository();
        final favorites = <int>[];
        final harness = await HeadlessAppHarness.mount(
          tester,
          createRuntime: (backend) => backend.createRuntime(
            downloadService: service,
            bookmarkRepository: bookmarks,
          ),
          additionalOverrides: [
            booruLoginDetailsProvider.overrideWith(
              (ref, config) => DefaultBooruLoginDetails(
                login: c.loggedIn ? 'user' : null,
                apiKey: c.loggedIn ? 'key' : null,
                url: config.url,
              ),
            ),
            favoriteRepoProvider.overrideWith(
              (ref, config) => FavoriteRepositoryBuilder(
                add: (postId) async {
                  favorites.add(postId);
                  return AddFavoriteStatus.success;
                },
                remove: (postId) async => true,
                isFavorited: (post) => false,
                canFavorite: () => true,
              ),
            ),
          ],
        );
        await harness.waitForListing(postId: 101);

        for (var i = 1; i <= 2; i++) {
          await harness.driver.openPostMenu(101);
          await harness.driver.choosePostMenuAction(
            appStrings(tester).download.download,
          );
          await harness.pumpUntil(() => service.requests.length == i);
          await harness.settle();
        }

        expect(bookmarks.bookmarks.map((b) => b.postId), [101]);
        expect(favorites, c.favorites);
      },
    );
  }
}
