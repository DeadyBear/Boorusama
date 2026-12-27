// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';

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

  testWidgets('shows only the blacklisted posts', (tester) async {
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.posts
          ..clear()
          ..addAll([
            TestPost(id: 1, tags: const {'spoilers'}),
            TestPost(id: 2, tags: const {'cat'}),
            TestPost(id: 3, tags: const {'spoilers', 'cat'}),
          ]);
        return backend.createRuntime();
      },
    );
    await harness.waitForListing(postId: 1);
    final grid = postController(tester);
    final t = appStrings(tester).posts.actions;

    Future<void> waitFor(Set<int> ids) async {
      bool matches() {
        final shown = {for (final post in grid.items) post.id};
        return shown.length == ids.length && shown.containsAll(ids);
      }

      for (var i = 0; i < 100 && !matches(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect({for (final post in grid.items) post.id}, ids);
      await harness.settle();
    }

    final button = find.byTooltip(t.only_blacklisted);
    expect(button, findsNothing);

    final blacklist = harness.read(globalBlacklistedTagsProvider.notifier);
    await blacklist.addTag('spoilers');
    await waitFor({2});
    await tester.tap(button);
    await waitFor({1, 3});
    expect(postTile(1), findsOneWidget);
    expect(postTile(2), findsNothing);

    // A tag that is turned off doesn't count.
    await grid.disableTag('spoilers');
    await waitFor({});
    await grid.enableTag('spoilers');
    await waitFor({1, 3});

    // There is a way back, even from an empty list.
    await grid.disableTag('spoilers');
    await waitFor({});
    await tester.tap(find.byTooltip(t.show_normal));
    await waitFor({1, 2, 3});
    expect(tester.takeException(), isNull);
  });
}
