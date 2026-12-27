// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/settings/src/pages/image_viewer_page.dart';
import 'package:boorusama/core/settings/src/widgets/settings_page_scaffold.dart';
import 'package:boorusama/core/settings/src/widgets/settings_search.dart';

import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

void main() {
  final field = find.descendant(
    of: find.byType(SettingsSearchField),
    matching: find.byType(TextField),
  );
  Finder result(String title) => find.descendant(
    of: find.byType(SettingsSearchResults),
    matching: find.text(title),
  );

  Future<HeadlessAppHarness> mount(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final harness = await HeadlessAppHarness.mount(tester);
    await harness.settle();
    await harness.driver.openSettings();
    await harness.pumpUntilFound(field);
    return harness;
  }

  testWidgets('finds a setting and scrolls to it', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).settings;

    await tester.enterText(field, 'nothing like this');
    await harness.settle();
    expect(find.text(t.find.no_results), findsOneWidget);

    // Words can be in any order, and don't have to be in the name.
    await tester.enterText(field, 'forward TAP');
    await harness.settle();
    await tester.tap(result(t.image_viewer.double_tap_seek));
    await harness.settle();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ImageViewerPage), findsOneWidget);
    expect(
      find.text(t.image_viewer.double_tap_seek).hitTestable(),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));

    // The results are still there after going back.
    await tester.binding.handlePopRoute();
    await harness.settle();
    expect(result(t.image_viewer.double_tap_seek), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens settings that are elsewhere in the app', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester);

    await tester.enterText(field, 'thumbnail');
    await harness.settle();
    expect(result(t.booru.listing.thumbnail_primary_action), findsOneWidget);
    await tester.ensureVisible(result(t.multi_search.thumbnail_buttons.title));
    await tester.tap(result(t.multi_search.thumbnail_buttons.title));
    await harness.settle();
    expect(find.byType(MultiSearchThumbnailSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every setting is on the page it leads to', (tester) async {
    final harness = await mount(tester);
    await tester.enterText(field, 'e');
    await harness.settle();
    final element = tester.element(find.byType(SettingsSearchResults));
    final results = element.widget as SettingsSearchResults;
    final items = settingsSearchItems(
      element,
      element as WidgetRef,
      results.pages,
    );
    final pages = {for (final page in results.pages) page.id: page.title};
    final open = SettingsPageNavigationScope.of(element).openDestination;
    final missing = <String>[];
    expect(items.where((e) => e.destinationId != null).length, greaterThan(50));

    for (final page in pages.keys) {
      open(page);
      await harness.settle();
      final list = find.descendant(
        of: find.byType(SettingsPageScaffold).last,
        matching: find.byType(Scrollable),
      );
      for (final item in items) {
        if (item.destinationId != page || item.title == pages[page]) continue;

        final controller = tester.state<ScrollableState>(list.first).position;
        controller.jumpTo(0);
        await tester.pump();
        final setting = find.descendant(
          of: find.byType(SettingsPageScaffold).last,
          matching: find.text(item.title),
        );
        while (setting.evaluate().isEmpty &&
            controller.pixels < controller.maxScrollExtent) {
          controller.jumpTo(
            (controller.pixels + 300).clamp(0, controller.maxScrollExtent),
          );
          await tester.pump();
        }
        if (setting.evaluate().isEmpty) missing.add('$page: ${item.title}');
      }
      await tester.binding.handlePopRoute();
      await harness.settle();
    }
    expect(missing, isEmpty);
  });
}
