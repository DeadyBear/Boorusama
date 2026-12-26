// Package imports:
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/search/types.dart';
import 'package:boorusama/core/multi_search/src/multi_search_grid_item.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/tag/providers.dart';
import 'package:boorusama/core/tags/tag/types.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  late MemoryGlobalBlacklistedTagRepository blacklist;
  late int lookups;
  late String profileName;

  /// Posts 1 and 2 are by the same artist, which only the site can tell.
  Future<HeadlessAppHarness> mount(
    WidgetTester tester, {
    List<String> artists = const ['some artist'],
    bool profileBlacklist = false,
  }) async {
    blacklist = MemoryGlobalBlacklistedTagRepository();
    lookups = 0;
    TestPost post(int id, String host) => TestPost(
      id: id,
      tags: {'cat', if (id < 3) 'some_artist'},
      originalImageUrl: 'https://$host/$id.jpg',
    );
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        profileName = backend.configB.name;
        backend.posts
          ..clear()
          ..addAll([for (var id = 1; id <= 3; id++) post(id, 'a.test')]);
        for (final site in [
          FakeBooruBackend.siteUrl,
          FakeBooruBackend.siteUrlB,
        ]) {
          backend.enqueuePostSuccess(
            siteUrl: site,
            query: 'cat',
            page: 1,
            result: testPostResult([
              for (var id = 1; id <= 3; id++) post(id, site),
            ]),
          );
        }
        return backend.createRuntime(
          configs: [
            backend.config,
            if (profileBlacklist)
              BooruConfig.fromJson({
                ...backend.configB.toJson(),
                'blacklistedTags': BlacklistConfigs(
                  combinationMode: BlacklistCombinationMode.merge.id,
                  blacklistedTags: '["some_artist"]',
                  enable: true,
                ).toJson(),
              })
            else
              backend.configB,
          ],
          globalBlacklistedTagRepository: blacklist,
        );
      },
      additionalOverrides: [
        tagExtractorProvider.overrideWith(
          (ref, config) => TagExtractorBuilder(
            siteHost: config.url,
            tagCache: null,
            fetcher: (post, options) {
              lookups++;
              return [
                Tag.noCount(name: 'cat', category: TagCategory.general()),
                for (final artist in artists)
                  Tag.noCount(name: artist, category: TagCategory.artist()),
              ];
            },
          ),
        ),
      ],
    );
    await harness.waitForListing(postId: 1);
    return harness;
  }

  Future<List<String>> names() async => [
    for (final tag in await blacklist.getBlacklist()) tag.name,
  ];

  /// Posts are filtered in an isolate, which needs real time.
  Future<void> waitFor(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(condition(), isTrue);
  }

  testWidgets('hides every post by the artist, and undo brings them back', (
    tester,
  ) async {
    final harness = await mount(tester);

    await harness.driver.openPostMenu(1);
    await harness.driver.choosePostMenuAction(
      appStrings(tester).post.action.hide_artist,
    );
    await waitFor(
      tester,
      () =>
          postTile(1).evaluate().isEmpty &&
          postTile(2).evaluate().isEmpty &&
          postTile(3).evaluate().isNotEmpty,
    );
    expect(await names(), ['some_artist']);
    expect(lookups, 1);

    await harness.pumpUntilFound(find.byType(SnackBarAction));
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await waitFor(
      tester,
      () =>
          postTile(1).evaluate().isNotEmpty &&
          postTile(2).evaluate().isNotEmpty,
    );
    expect(await names(), isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('hides and unhides from the details page', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final harness = await mount(tester);
    final t = appStrings(tester).post.action;

    Future<void> choose(String label) async {
      // Buttons that don't fit are in the menu.
      if (find.byTooltip(label).hitTestable().evaluate().isEmpty) {
        await tester.tap(find.byIcon(Icons.more_horiz).hitTestable().last);
        await harness.pumpUntilFound(find.text(label));
        await harness.settle();
        await tester.tap(find.text(label).last);
      } else {
        await tester.tap(find.byTooltip(label).hitTestable().last);
      }
      await harness.settle();
    }

    await harness.driver.openPost(1);
    await choose(t.hide_artist);
    expect(await names(), ['some_artist']);

    await tester.pump(const Duration(seconds: 6));
    await harness.settle();
    await choose(t.unhide_artist);
    expect(await names(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks which artist when there are several', (tester) async {
    final harness = await mount(tester, artists: ['some artist', 'other']);
    final t = appStrings(tester).post;

    await harness.driver.openPostMenu(1);
    await harness.driver.choosePostMenuAction(t.action.hide_artist);
    await harness.pumpUntilFound(find.text(t.choose_artist));
    await harness.settle();
    await tester.tap(find.text('other'));
    await harness.pumpUntilFound(find.byType(SnackBarAction));
    expect(await names(), ['other']);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('says so when the post has no artist', (tester) async {
    final harness = await mount(tester, artists: ['banned artist']);
    final t = appStrings(tester).post;

    await harness.driver.openPostMenu(1);
    await harness.driver.choosePostMenuAction(t.action.hide_artist);
    await harness.pumpUntilFound(find.text(t.no_artist));
    expect(await names(), isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('hides the artist on all sites in multi-search', (tester) async {
    final harness = await mount(tester);
    final tiles = find.byType(MultiSearchGridItem);

    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/multi_search?$kInitialQueryKey=cat').ignore();
    await harness.pumpUntil(() => tiles.evaluate().length == 6);
    await harness.settle();

    await tester.longPress(tiles.first);
    await tester.pump();
    await harness.pumpUntilFound(find.byType(KurumiContextMenuTile));
    await harness.settle();
    await harness.driver.choosePostMenuAction(
      appStrings(tester).post.action.hide_artist,
    );
    await waitFor(tester, () => tiles.evaluate().length == 2);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('picks the blacklists used in multi-search', (tester) async {
    final harness = await mount(tester, profileBlacklist: true);
    final tiles = find.byType(MultiSearchGridItem);
    final t = appStrings(tester).multi_search.blacklists;

    GoRouter.of(
      tester.element(postGrid().first),
    ).push('/multi_search?$kInitialQueryKey=cat').ignore();
    // The profile of the second site hides artists 1 and 2 on both sites.
    await waitFor(tester, () => tiles.evaluate().length == 2);
    await harness.settle();

    Future<void> toggle(String label) async {
      await tester.tap(find.text(t.title));
      await harness.pumpUntilFound(find.text(label));
      await harness.settle();
      await tester.tap(find.text(label));
      await harness.settle();
      await tester.tapAt(const Offset(20, 20));
      await harness.settle();
      expect(find.text(label), findsNothing);
    }

    final profile = t.profile(site: profileName);
    await toggle(profile);
    await waitFor(tester, () => tiles.evaluate().length == 6);

    // Hiding an artist works with the global blacklist off.
    await toggle(t.global);
    await tester.longPress(tiles.first);
    await tester.pump();
    await harness.pumpUntilFound(find.byType(KurumiContextMenuTile));
    await harness.settle();
    await harness.driver.choosePostMenuAction(
      appStrings(tester).post.action.hide_artist,
    );
    await waitFor(tester, () => tiles.evaluate().length == 2);
    await tester.pump(const Duration(seconds: 6));
    await harness.settle();

    await toggle(t.hidden_artists);
    await waitFor(tester, () => tiles.evaluate().length == 6);
    await toggle(profile);
    await waitFor(tester, () => tiles.evaluate().length == 2);
    expect(tester.takeException(), isNull);
  });
}
