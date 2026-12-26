// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/widgets/widgets.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_driver.dart';
import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  for (final via in PostMenuOpener.values) {
    testWidgets(
      'selects posts from the grid menu by ${via.label} and downloads them together',
      (tester) async {
        final service = MemoryDownloadService();
        final harness = await HeadlessAppHarness.mount(
          tester,
          createRuntime: (backend) =>
              backend.createRuntime(downloadService: service),
        );

        await harness.waitForListing(postId: 102);
        final strings = appStrings(tester);

        await harness.driver.openPostMenu(101, via: via);
        await harness.driver.choosePostMenuAction(
          strings.generic.action.select,
        );
        await tester.tap(postTile(102));
        await tester.pump();

        await tester.tap(
          find.widgetWithText(MultiSelectButton, strings.download.download),
        );
        await harness.pumpUntil(
          () => service.requests.length == 2,
          description: 'both selected posts to download',
        );

        expect(
          service.requests.map((request) => request.url),
          unorderedEquals([
            'https://headless.booru.test/posts/101.jpg',
            'https://headless.booru.test/posts/102.jpg',
          ]),
        );
        expect(find.byType(MultiSelectionActionBar), findsNothing);
      },
    );
  }

  Future<HeadlessAppHarness> mount(
    WidgetTester tester, {
    MemoryBookmarkRepository? bookmarks,
    MemoryMiscDataStore? store,
    List<int>? liked,
  }) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) => backend.createRuntime(
        bookmarkRepository: bookmarks,
        miscDataStore: store,
      ),
      additionalOverrides: [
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
              liked?.add(id);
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
    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(
      appStrings(tester).generic.action.select,
    );
    await harness.settle();
    return harness;
  }

  testWidgets('holding a post while selecting offers actions for all of them', (
    tester,
  ) async {
    final store = MemoryMiscDataStore();
    final harness = await mount(tester, store: store);
    final t = appStrings(tester).post.bulk;

    // Holding a post that isn't selected yet adds it.
    await harness.driver.openPostMenu(102);
    await harness.settle();
    expect(find.text(t.selected(n: 2)), findsOneWidget);
    await harness.driver.choosePostMenuAction(t.hide);
    await harness.pumpUntil(
      () =>
          postTile(101).evaluate().isEmpty && postTile(102).evaluate().isEmpty,
    );
    expect(find.byType(MultiSelectionActionBar), findsNothing);

    await harness.pumpUntilFound(find.byType(SnackBarAction));
    await harness.settle();
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await harness.pumpUntilFound(postTile(102));
    expect(postTile(101), findsOneWidget);
    expect(store.get('hidden_posts_headless.booru.test'), '[]');
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens while still holding, and not when dragging a range', (
    tester,
  ) async {
    final harness = await mount(tester);
    final menu = find.text(appStrings(tester).post.bulk.selected(n: 2));

    final hold = await tester.startGesture(tester.getCenter(postTile(102)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(menu, findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(menu, findsOneWidget);
    // Moving on after all selects a range instead.
    await hold.moveBy(const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(menu, findsNothing);
    await hold.up();
    await harness.settle();
    expect(menu, findsNothing);

    final drag = await tester.startGesture(tester.getCenter(postTile(102)));
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(tester.getCenter(postTile(101)));
    await tester.pump(const Duration(milliseconds: 500));
    await drag.up();
    await harness.settle();
    expect(find.byType(KurumiContextMenuTile), findsNothing);
    expect(find.byType(MultiSelectionActionBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('likes and unbookmarks the selected posts', (tester) async {
    final bookmarks = MemoryBookmarkRepository();
    final liked = <int>[];
    final harness = await mount(tester, bookmarks: bookmarks, liked: liked);
    final t = appStrings(tester).post;

    await harness.driver.openPostMenu(102);
    await harness.driver.choosePostMenuAction(t.detail.add_to_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 2);
    await tester.pump(const Duration(seconds: 6));

    Future<void> openForBoth() async {
      await harness.driver.openPostMenu(101);
      await harness.driver.choosePostMenuAction(
        appStrings(tester).generic.action.select,
      );
      await harness.settle();
      await harness.driver.openPostMenu(102);
      await harness.settle();
    }

    await openForBoth();
    expect(find.text(t.detail.add_to_bookmark), findsNothing);
    await harness.driver.choosePostMenuAction(t.detail.remove_from_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.isEmpty);
    await tester.pump(const Duration(seconds: 6));

    await openForBoth();
    await harness.driver.choosePostMenuAction(t.action.favorite);
    await tester.pump(const Duration(seconds: 2));
    await harness.pumpUntilFound(find.text(t.bulk.liked(n: 2)));
    expect(liked, unorderedEquals([101, 102]));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides the selected posts from the toolbar', (tester) async {
    final store = MemoryMiscDataStore();
    final harness = await mount(tester, store: store);

    await tester.tap(
      find.widgetWithText(
        MultiSelectButton,
        appStrings(tester).post.bulk.hide,
      ),
    );
    await harness.pumpUntil(() => postTile(101).evaluate().isEmpty);
    expect(store.get('hidden_posts_headless.booru.test'), '[101]');
    await tester.pump(const Duration(seconds: 6));
  });
}
