// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/images/manual_loading.dart';
import 'package:boorusama/core/posts/details/src/widgets/post_media.dart';

import '../support/fakes/test_post.dart';
import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

TestPost _post(int id) => TestPost(
  id: id,
  thumbnailImageUrl: 'https://a.test/$id-small.png',
  sampleImageUrl: 'https://a.test/$id-sample.png',
  originalImageUrl: 'https://a.test/$id.png',
);

void main() {
  testWidgets('only loads the images that were asked for', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.posts.addAll([_post(1), _post(2), _post(3)]);
        return backend.createRuntime();
      },
    );
    await harness.waitForListing(postId: 1);
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final t = appStrings(tester).manual_images;
    Finder loaded(int id) => find.descendant(
      of: postTile(id),
      matching: find.byType(BooruRawImage),
    );
    expect(find.byTooltip(t.load_all), findsNothing);
    expect(loaded(1), findsOneWidget);

    await container
        .read(manualImageLoadingProvider.notifier)
        .set(enabled: true);
    await harness.settle();
    for (var id = 1; id <= 3; id++) {
      expect(loaded(id), findsNothing);
    }

    // One from its menu.
    await harness.driver.openPostMenu(2);
    await harness.driver.choosePostMenuAction(t.load);
    await harness.settle();
    expect(loaded(2), findsOneWidget);
    expect(loaded(1), findsNothing);

    // An open post waits too, and brings its thumbnail along.
    await harness.driver.openPost(1);
    final media = find.byWidgetPredicate((widget) => widget is PostMedia);
    final load = find.descendant(
      of: media,
      matching: find.widgetWithText(FilledButton, t.load),
    );
    await harness.pumpUntilFound(load.hitTestable());
    await tester.tap(load.hitTestable().first);
    await harness.settle();
    expect(load.hitTestable(), findsNothing);
    expect(
      find.descendant(of: media, matching: find.byType(BooruRawImage)),
      findsWidgets,
    );
    await harness.driver.goBack();
    await harness.settle();
    expect(loaded(1), findsOneWidget);
    expect(loaded(3), findsNothing);

    await tester.tap(find.byTooltip(t.load_all));
    await harness.settle();
    expect(loaded(3), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
