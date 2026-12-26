// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/posts/listing/providers.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('a blacklisted tag stays off until turned on again', (
    tester,
  ) async {
    final store = MemoryMiscDataStore();
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.posts
          ..clear()
          ..addAll([
            TestPost(id: 1, tags: const {'spoilers'}),
            TestPost(id: 2, tags: const {'cat'}),
          ]);
        return backend.createRuntime(miscDataStore: store);
      },
    );
    await harness.waitForListing(postId: 1);
    final grid = postController(tester);

    // Posts are filtered in an isolate, which needs real time.
    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 100 && !condition(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    bool shown() => grid.items.any((e) => e.id == 1);
    Future<void> refresh() async {
      var done = false;
      final future = grid.refresh().whenComplete(() => done = true);
      await waitFor(() => done);
      await future;
    }

    final blacklist = harness.read(globalBlacklistedTagsProvider.notifier);
    await blacklist.addTag('spoilers');
    await waitFor(() => !shown());

    await grid.disableTag('spoilers');
    await waitFor(shown);
    await refresh();
    expect(shown(), isTrue);
    expect(store.get('disabled_blacklist_tags'), '["spoilers"]');

    // Another tag doesn't turn it on again.
    await blacklist.addTag('dog');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(shown(), isTrue);

    await grid.enableTag('spoilers');
    await waitFor(() => !shown());
    await refresh();
    expect(shown(), isFalse);
    expect(store.get('disabled_blacklist_tags'), '[]');

    // Blacklisting it again turns it on.
    await grid.disableTag('spoilers');
    await waitFor(shown);
    await blacklist.addTag('spoilers');
    await waitFor(() => !shown());
    expect(tester.takeException(), isNull);
  });
}
