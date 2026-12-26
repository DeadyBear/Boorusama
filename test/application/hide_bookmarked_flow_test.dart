// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/multi_search/src/multi_search_grid_item.dart';
import 'package:boorusama/core/posts/listing/src/widgets/hide_bookmarked_button.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/settings/providers.dart';

import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _shared = '0cc175b9c0f1b6a831c399e269772661';

TestPost _post(int id, String host, [String md5 = '']) => TestPost(
  id: id,
  md5: md5,
  originalImageUrl: 'https://$host/$id.jpg',
);

void main() {
  late FakeBooruBackend backend;

  Future<(HeadlessAppHarness, ProviderContainer)> mount(
    WidgetTester tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (b) {
        backend = b;
        void page(String site, String query, int page, List<TestPost> posts) =>
            b.enqueuePostSuccess(
              siteUrl: site,
              query: query,
              page: page,
              result: testPostResult(posts),
            );
        page(FakeBooruBackend.siteUrl, '', 1, [
          _post(1, 'a.test'),
          _post(2, 'a.test'),
        ]);
        page(FakeBooruBackend.siteUrl, '', 2, [_post(3, 'a.test')]);
        page(FakeBooruBackend.siteUrl, '', 3, []);
        page(FakeBooruBackend.siteUrl, 'cat', 1, [
          _post(4, 'a.test', _shared),
          _post(5, 'a.test'),
        ]);
        page(FakeBooruBackend.siteUrlB, 'cat', 1, [
          _post(6, 'b.test', _shared),
        ]);
        return b.createRuntime(configs: [b.config, b.configB]);
      },
    );
    await harness.waitForListing(postId: 1);
    return (
      harness,
      ProviderScope.containerOf(tester.element(postGrid().first)),
    );
  }

  final button = find.byType(HideBookmarkedButton).hitTestable();

  testWidgets('hides bookmarked posts on the fly, and loads more to fill the '
      'screen', (tester) async {
    final (harness, container) = await mount(tester);
    final bookmarks = container.read(bookmarkProvider.notifier);
    final auth = backend.config.auth;
    await bookmarks.addBookmarks(auth, [
      _post(1, 'a.test'),
      _post(2, 'a.test'),
    ]);
    await harness.settle();
    expect(postTile(1), findsOneWidget);

    await tester.tap(button.first);
    await harness.pumpUntilFound(postTile(3));
    expect(postTile(1), findsNothing);
    expect(postTile(2), findsNothing);
    expect(
      container.read(settingsProvider).bookmarkFilterType.shouldFilterBookmarks,
      isTrue,
    );

    // Everything is hidden, but the button stays.
    await bookmarks.addBookmarks(auth, [_post(3, 'a.test')]);
    await postController(tester).refreshHiddenPosts();
    await harness.pumpUntilFound(
      find.text(appStrings(tester).posts.bookmarked_hidden(n: 3)),
    );
    await tester.tap(button.first);
    await harness.pumpUntilFound(postTile(1));
    expect(postTile(2), findsOneWidget);
    expect(postTile(3), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides images bookmarked on any site in multi-search', (
    tester,
  ) async {
    final (harness, container) = await mount(tester);
    await container.read(bookmarkProvider.notifier).addBookmarks(
      backend.configB.auth,
      [_post(6, 'b.test', _shared)],
    );
    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/multi_search?$kInitialQueryKey=cat').ignore();
    final tiles = find.byType(MultiSearchGridItem);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    await harness.settle();

    await tester.tap(button.last);
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(button.last);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    expect(tester.takeException(), isNull);
  });
}
