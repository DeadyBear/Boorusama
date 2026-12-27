// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/multi_search/src/multi_search_site_chips.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/search/queries/types.dart';
import 'package:boorusama/core/search/search/src/views/simple_tag_search_view.dart';
import 'package:boorusama/core/tags/metatag/providers.dart';
import 'package:boorusama/core/tags/metatag/types.dart';

import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  late FakeBooruBackend fake;

  Future<HeadlessAppHarness> openSearch(
    WidgetTester tester,
    String query,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: FakeBooruBackend(
        extraLanguages: {
          BooruType.gelbooruV2: const DefaultQueryLanguage(),
        },
      ),
      createRuntime: (backend) {
        fake = backend;
        return backend.createRuntime(
          configs: [
            backend.config,
            BooruConfig.fromJson({
              ...backend.configB.toJson(),
              'booruId': BooruType.gelbooruV2.id,
              'booruIdHint': BooruType.gelbooruV2.id,
            }),
          ],
        );
      },
      additionalOverrides: [
        metatagCatalogProvider.overrideWith(
          (ref, config) => switch (config.url) {
            FakeBooruBackend.siteUrl => const MetatagCatalog(
              metatags: [
                Metatag(name: 'rating'),
                Metatag(name: 'order'),
                Metatag(name: 'age'),
              ],
              defaults: [],
            ),
            _ => const MetatagCatalog(
              metatags: [
                Metatag(name: 'rating'),
                Metatag(name: 'sort'),
              ],
              defaults: [],
            ),
          },
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    fake.requests.clear();
    GoRouter.of(tester.element(postGrid().first))
        .push(
          Uri(
            path: '/multi_search',
            queryParameters: {kInitialQueryKey: query},
          ).toString(),
        )
        .ignore();
    await harness.pumpUntilFound(find.byType(MultiSearchPage));
    await harness.pumpUntil(() => fake.postRequests.length >= 2);
    await harness.settle();
    return harness;
  }

  String? sentTo(String site) =>
      fake.postRequests.where((e) => e.siteUrl == site).firstOrNull?.query;

  testWidgets('sends each site its own filters until turned off', (
    tester,
  ) async {
    final harness = await openSearch(
      tester,
      'cat order:score rating:g age:<1w',
    );
    final t = appStrings(tester).multi_search.translation;
    expect(
      sentTo(FakeBooruBackend.siteUrl),
      'cat order:score rating:g age:<1w',
    );
    expect(
      sentTo(FakeBooruBackend.siteUrlB),
      'cat sort:score:desc rating:safe',
    );

    await tester.tap(find.byType(TranslationNote));
    await harness.settle();
    expect(
      find.textContaining(t.left_out(tags: 'age:<1w')),
      findsOneWidget,
    );

    fake.requests.clear();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump(const Duration(seconds: 1));
    await harness.pumpUntil(() => fake.postRequests.length >= 2);
    expect(
      sentTo(FakeBooruBackend.siteUrlB),
      'cat order:score rating:g age:<1w',
    );
    await tester.binding.handlePopRoute();
    await harness.settle();
    expect(find.byIcon(Icons.translate), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses tags matched by the user', (tester) async {
    final harness = await openSearch(tester, 'saber');
    final t = appStrings(tester).multi_search.translation;
    // Nothing to say while every site gets what was typed.
    expect(find.textContaining('Translated for'), findsNothing);

    await tester.dragUntilVisible(
      find.text(t.title),
      find.descendant(
        of: find.byType(MultiSearchSiteChips),
        matching: find.byType(ListView),
      ),
      const Offset(-100, 0),
    );
    await tester.ensureVisible(find.text(t.title));
    await harness.settle();
    await tester.tap(find.text(t.title));
    await harness.settle();
    expect(find.byType(TranslationSheet), findsOneWidget);
    await tester.ensureVisible(find.text(t.add));
    await tester.tap(find.text(t.add));
    await harness.settle();

    Finder inEditor(Finder finder) =>
        find.descendant(of: find.byType(TagNamesEditor), matching: finder);
    Finder save() => inEditor(find.byType(FilledButton));

    for (final (site, name) in [
      ('Headless Booru', 'Saber'),
      ('Headless Booru B', 'saber fate'),
    ]) {
      expect(tester.widget<FilledButton>(save()).onPressed, isNull);
      await tester.tap(inEditor(find.text(site)));
      await harness.settle();
      await tester.enterText(
        find.descendant(
          of: find.byType(SimpleTagSearchView),
          matching: find.byType(TextField),
        ),
        name,
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await harness.settle();
      expect(find.byType(SimpleTagSearchView), findsNothing);
    }
    fake.requests.clear();
    await tester.tap(save());
    await tester.pump(const Duration(seconds: 1));
    await harness.settle();
    expect(find.text('saber = saber_fate'), findsOneWidget);
    await harness.pumpUntil(() => fake.postRequests.length >= 2);
    expect(sentTo(FakeBooruBackend.siteUrl), 'saber');
    expect(sentTo(FakeBooruBackend.siteUrlB), 'saber_fate');
    expect(tester.takeException(), isNull);
  });
}
