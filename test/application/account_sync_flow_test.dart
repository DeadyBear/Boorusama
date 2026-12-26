// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/account_sync/providers.dart';
import 'package:boorusama/core/account_sync/types.dart';
import 'package:boorusama/core/router.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _shared = '0cc175b9c0f1b6a831c399e269772661';

TestPost _post(int id, String host) => TestPost(
  id: id,
  md5: _shared,
  originalImageUrl: 'https://$host/$id.jpg',
);

void main() {
  testWidgets('copies a bookmark to the other site from the sync page', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final bookmarks = MemoryBookmarkRepository();
    final data = MemoryMiscDataStore();
    late FakeBooruBackend backend;
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (b) {
        backend = b
          ..posts.add(_post(1, 'a.test'))
          ..enqueuePostSuccess(
            siteUrl: FakeBooruBackend.siteUrlB,
            query: 'md5:$_shared',
            page: 1,
            result: testPostResult([_post(9, 'b.test')]),
          );
        return b.createRuntime(
          configs: [b.config, b.configB],
          bookmarkRepository: bookmarks,
          miscDataStore: data,
        );
      },
      additionalOverrides: [
        syncDelayProvider.overrideWithValue((_) async {}),
      ],
    );
    await harness.waitForListing(postId: 101);
    final t = appStrings(tester);

    await harness.driver.openPostMenu(1);
    await harness.driver.choosePostMenuAction(t.post.detail.add_to_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 1);
    await tester.pump(const Duration(seconds: 6));

    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/account_sync').ignore();
    await harness.pumpUntilFound(find.text(t.account_sync.start));
    await harness.settle();

    for (final (index, site) in [backend.config, backend.configB].indexed) {
      await tester.tap(find.byType(DropdownButton<int>).at(index));
      await harness.settle();
      await tester.tap(find.text(site.name).hitTestable().last);
      await harness.settle();
    }
    // The test sites have no login for likes.
    await tester.tap(find.text(t.account_sync.likes));
    await harness.settle();
    await tester.ensureVisible(find.text(t.account_sync.start));
    await tester.tap(find.text(t.account_sync.start));
    await harness.pumpUntilFound(find.text(t.account_sync.finished));

    expect(bookmarks.bookmarks.map((e) => e.originalUrl), [
      'https://a.test/1.jpg',
      'https://b.test/9.jpg',
    ]);
    final job = SyncStore(data).loadJob()!;
    expect(job.status, SyncStatus.finished);
    expect(job.counts, const SyncCounts(bookmarked: 1));
  });
}
