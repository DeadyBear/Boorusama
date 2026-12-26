// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/settings/widgets.dart';
import 'package:boorusama/core/router.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  late MemoryBookmarkRepository bookmarks;
  late List<int> liked;

  Future<HeadlessAppHarness> mount(
    WidgetTester tester, {
    bool loggedIn = true,
  }) async {
    bookmarks = MemoryBookmarkRepository();
    liked = [];
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.posts
          ..clear()
          ..addAll([
            for (final id in [101, 102])
              TestPost(id: id, originalImageUrl: 'https://a.test/$id.jpg'),
          ]);
        return backend.createRuntime(bookmarkRepository: bookmarks);
      },
      additionalOverrides: [
        if (loggedIn)
          booruLoginDetailsProvider.overrideWith(
            (ref, config) => DefaultBooruLoginDetails(
              login: 'user',
              apiKey: 'key',
              url: config.url,
            ),
          ),
        favoriteRepoProvider.overrideWith(
          (ref, config) => FavoriteRepositoryBuilder(
            add: (id) async {
              liked.add(id);
              return AddFavoriteStatus.success;
            },
            remove: (id) async => true,
            isFavorited: (post) => false,
            filter: (ids) async => const [],
            canFavorite: () => true,
          ),
        ),
      ],
    );
    await harness.waitForListing(postId: 102);
    return harness;
  }

  Future<void> turnOn(WidgetTester tester, HeadlessAppHarness harness) async {
    await harness.driver.openSettings(section: 'Search');
    await harness.driver.tapAndSettle(
      find.byType(FavoriteOnBookmarkTile),
      ensureVisible: true,
    );
    expect(
      (harness.runtime.dependencies.settingsRepository
              as MemorySettingsRepository)
          .savedSettings
          .last
          .favoriteOnBookmark,
      isTrue,
    );
    while (postTile(101).hitTestable().evaluate().isEmpty) {
      await harness.driver.goBack();
      await harness.settle();
    }
  }

  Future<void> bookmark(HeadlessAppHarness harness, int id) async {
    final count = bookmarks.bookmarks.length;
    await harness.driver.openPostMenu(id);
    await harness.settle();
    await harness.driver.choosePostMenuAction(
      appStrings(harness.tester).post.detail.add_to_bookmark,
    );
    await harness.pumpUntil(() => bookmarks.bookmarks.length > count);
    await harness.tester.pump(const Duration(seconds: 6));
  }

  testWidgets('favorites bookmarked posts once turned on', (tester) async {
    final harness = await mount(tester);

    await bookmark(harness, 101);
    expect(liked, isEmpty);

    await turnOn(tester, harness);
    await bookmark(harness, 102);
    expect(liked, [102]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only bookmarks without an account', (tester) async {
    final harness = await mount(tester, loggedIn: false);

    await turnOn(tester, harness);
    await bookmark(harness, 101);
    expect(liked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('works for selected posts', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester);

    await turnOn(tester, harness);
    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.generic.action.select);
    await harness.driver.openPostMenu(102);
    await harness.driver.choosePostMenuAction(t.post.detail.add_to_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 2);
    await tester.pump(const Duration(seconds: 2));
    await harness.pumpUntil(() => liked.length == 2);
    expect(liked, unorderedEquals([101, 102]));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('works in multi-search', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester);

    await turnOn(tester, harness);
    final router = GoRouter.of(tester.element(postGrid().first));
    router.push('/multi_search?$kInitialQueryKey=').ignore();
    final tiles = find.byType(MultiSearchGridItem);
    await harness.pumpUntilFound(tiles);
    await harness.settle();
    await tester.longPress(tiles.first);
    await tester.pump();
    await harness.pumpUntilFound(find.text(t.post.detail.add_to_bookmark));
    await harness.settle();
    await harness.driver.choosePostMenuAction(t.post.detail.add_to_bookmark);
    await harness.pumpUntil(() => liked.isNotEmpty);
    expect(liked, hasLength(1));
    expect(bookmarks.bookmarks, hasLength(1));
    await tester.pump(const Duration(seconds: 6));
  });
}
