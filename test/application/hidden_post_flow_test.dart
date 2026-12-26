// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/posts/listing/providers.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets('hides a post from its grid menu and restores it with undo', (
    tester,
  ) async {
    final store = MemoryMiscDataStore();
    final harness = await _mount(tester, store);

    await _hideFromMenu(tester, harness);
    await harness.pumpUntil(() => postTile(101).evaluate().isEmpty);
    expect(store.get('hidden_posts_headless.booru.test'), '[101]');

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await harness.pumpUntilFound(postTile(101));
    expect(store.get('hidden_posts_headless.booru.test'), '[]');
  });

  testWidgets('keeps a post hidden after a refresh until it is revealed', (
    tester,
  ) async {
    final harness = await _mount(tester, MemoryMiscDataStore());

    await _hideFromMenu(tester, harness);
    await harness.pumpUntil(() => postTile(101).evaluate().isEmpty);

    final controller = postController(tester);
    final refresh = controller.refresh();
    await harness.pumpUntil(() => !controller.refreshing);
    await refresh;
    expect(controller.items.map((post) => post.id), isNot(contains(101)));

    final reveal = controller.disableTag(kHiddenPostsFilter);
    await harness.pumpUntilFound(postTile(101));
    await reveal;

    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(
      appStrings(tester).post.action.unhide,
    );
    await harness.pumpUntil(() => controller.visibleHiddenTags.value.isEmpty);
    expect(controller.items.map((post) => post.id), contains(101));
  });

  testWidgets('hides a post from its details page', (tester) async {
    final store = MemoryMiscDataStore();
    final harness = await _mount(tester, store);

    await harness.driver.openPost(101);
    await tester.tap(
      find.byIcon(KurumiIcons.hiddenLegacy.data).hitTestable().first,
    );
    await harness.pumpUntil(
      () => store.get('hidden_posts_headless.booru.test') == '[101]',
    );
    await harness.pumpUntilFound(
      find.byIcon(KurumiIcons.visibleLegacy.data),
    );
    expect(tester.takeException(), isNull);
  });
}

Future<HeadlessAppHarness> _mount(
  WidgetTester tester,
  MemoryMiscDataStore store,
) async {
  final harness = await HeadlessAppHarness.mount(
    tester,
    createRuntime: (backend) => backend.createRuntime(miscDataStore: store),
  );
  await harness.waitForListing(postId: 101);
  return harness;
}

Future<void> _hideFromMenu(
  WidgetTester tester,
  HeadlessAppHarness harness,
) async {
  await harness.driver.openPostMenu(101);
  await harness.driver.choosePostMenuAction(
    appStrings(tester).post.action.hide,
  );
}
