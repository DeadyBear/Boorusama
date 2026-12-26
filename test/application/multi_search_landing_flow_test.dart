// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/multi_search/src/multi_search_grid_item.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/search/saved/types.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/metatag/providers.dart';
import 'package:boorusama/core/tags/metatag/types.dart';
import 'package:boorusama/core/tags/tag/providers.dart';
import 'package:boorusama/core/tags/tag/types.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  late MemorySearchHistoryRepository history;

  Future<HeadlessAppHarness> mount(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    history = MemorySearchHistoryRepository();
    final saved = MemorySavedSearchRepository();
    await saved.seed([
      const SavedSearchDraft(tags: ['fav_everywhere']),
      SavedSearchDraft(
        tags: const ['fav_on_b'],
        siteUrl: savedSearchSiteOf(FakeBooruBackend.siteUrlB),
      ),
      SavedSearchDraft(
        tags: const ['fav_elsewhere'],
        siteUrl: savedSearchSiteOf('https://elsewhere.test/'),
      ),
    ]);
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        for (final site in [
          FakeBooruBackend.siteUrl,
          FakeBooruBackend.siteUrlB,
        ]) {
          backend.enqueuePostSuccess(
            siteUrl: site,
            query: 'cat',
            page: 1,
            result: testPostResult([
              TestPost(
                id: 1,
                tags: const {'cat', 'someone'},
                originalImageUrl: '${site}1.jpg',
              ),
            ]),
          );
        }
        return backend.createRuntime(
          configs: [backend.config, backend.configB],
          searchHistoryRepository: history,
          savedSearchRepository: saved,
        );
      },
      additionalOverrides: [
        metatagCatalogProvider.overrideWith(
          (ref, config) => switch (config.url) {
            FakeBooruBackend.siteUrl => const MetatagCatalog(
              metatags: [
                Metatag(name: 'rating'),
                Metatag(name: 'order', description: 'Sorting'),
              ],
              defaults: ['rating', 'order'],
            ),
            _ => const MetatagCatalog(
              metatags: [
                Metatag(name: 'rating'),
                Metatag(name: 'sort'),
              ],
              defaults: ['rating', 'sort'],
            ),
          },
        ),
        tagExtractorProvider.overrideWith(
          (ref, config) => TagExtractorBuilder(
            siteHost: config.url,
            tagCache: null,
            // Only the second site knows the categories.
            fetcher: (post, options) => switch (config.url) {
              FakeBooruBackend.siteUrl => throw Exception('down'),
              _ => [
                Tag.noCount(name: 'cat', category: TagCategory.general()),
                Tag.noCount(name: 'someone', category: TagCategory.artist()),
              ],
            },
          ),
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    return harness;
  }

  String text(WidgetTester tester) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byType(MultiSearchPage),
          matching: find.byType(TextField),
        ),
      )
      .controller!
      .text;

  testWidgets('opens from the home search bar and offers metatags, favorites '
      'and history', (tester) async {
    final harness = await mount(tester);
    await tester.tap(find.byType(MultiSearchButton).hitTestable().first);
    await harness.pumpUntilFound(find.byType(MultiSearchPage));
    await harness.settle();

    // Metatags of both sites, each once.
    expect(find.text('rating'), findsOneWidget);
    expect(find.text('order'), findsOneWidget);
    expect(find.text('sort'), findsOneWidget);
    expect(find.text('fav_everywhere'), findsOneWidget);
    expect(find.text('fav_on_b'), findsOneWidget);
    expect(find.text('fav_elsewhere'), findsNothing);

    await tester.tap(find.text('fav_on_b'));
    await harness.settle();
    expect(text(tester), 'fav_on_b ');
    await tester.tap(find.text('order'));
    await harness.settle();
    expect(text(tester), 'fav_on_b order:');

    await tester.enterText(
      find.descendant(
        of: find.byType(MultiSearchPage),
        matching: find.byType(TextField),
      ),
      'cat',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await harness.pumpUntilFound(find.byType(MultiSearchGridItem));
    await harness.settle();
    expect((await history.getHistories()).map((e) => e.query), ['cat']);
    expect(find.text('rating'), findsNothing);

    // Clearing the text offers them again, now with the last search.
    await tester.tap(
      find.byTooltip(appStrings(tester).generic.action.clear),
    );
    await tester.showKeyboard(
      find.descendant(
        of: find.byType(MultiSearchPage),
        matching: find.byType(TextField),
      ),
    );
    await harness.settle();
    await tester.tap(find.text('cat'));
    await harness.settle();
    expect(text(tester), 'cat ');

    // Back returns to the results before leaving the page.
    await tester.binding.handlePopRoute();
    await harness.settle();
    expect(find.byType(MultiSearchPage), findsOneWidget);
    expect(find.text('rating'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens from the profile list and the search page', (
    tester,
  ) async {
    final harness = await mount(tester);
    await tester.tap(find.byIcon(KurumiIcons.menu.data).hitTestable().first);
    await harness.settle();
    await tester.tap(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (e) => '${e.runtimeType}'.startsWith('BooruSelector'),
            ),
            matching: find.byType(MultiSearchButton),
          )
          .hitTestable()
          .first,
    );
    await harness.pumpUntilFound(find.byType(MultiSearchPage));
    await harness.settle();

    final router = GoRouter.of(tester.element(find.byType(MultiSearchPage)));
    router
      ..pop()
      ..push('/search').ignore();
    await harness.pumpUntilFound(find.byType(QueryActionsSection));
    await harness.settle();
    await harness.driver.addSearchTag('cat');
    await tester.tap(find.byType(MultiSearchButton).hitTestable().last);
    await harness.pumpUntilFound(find.byType(MultiSearchGridItem));
    expect(text(tester), 'cat');
    await harness.settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('groups the tags of a post by category', (tester) async {
    final harness = await mount(tester);
    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/multi_search?$kInitialQueryKey=cat').ignore();
    await harness.pumpUntilFound(find.byType(MultiSearchGridItem));
    await harness.settle();
    await tester.tap(find.byType(MultiSearchGridItem).last);
    await harness.pumpUntilFound(find.byType(MultiSearchPostToolbar));
    await harness.settle();

    // Pull up the details sheet.
    await tester.fling(
      find.byType(MultiSearchDetailsPage),
      const Offset(0, -500),
      1500,
    );
    await harness.settle();
    final counter = find.text(appStrings(tester).tags.counter(n: 2));
    await tester.ensureVisible(counter.last);
    await harness.settle();
    await tester.tap(counter.last);
    await harness.pumpUntilFound(find.text('Artist'));
    expect(find.text('General'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
