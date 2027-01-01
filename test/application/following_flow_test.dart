// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/core/following/widgets.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/my_lists/providers.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/search/local/widgets.dart';
import 'package:boorusama/core/search/queries/types.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/tag/providers.dart';
import 'package:boorusama/core/tags/tag/types.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  late FakeBooruBackend fake;
  late MemoryMiscDataStore store;
  final tiles = find.byType(MultiSearchGridItem);

  Future<HeadlessAppHarness> mount(
    WidgetTester tester, {
    List<String> followed = const [],
    Map<String, int> seen = const {},
    List<ArtistSuggestion> suggestions = const [],
  }) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    store = MemoryMiscDataStore();
    if (followed.isNotEmpty) {
      await store.put(
        'followed_artists',
        jsonEncode([for (final name in followed) FollowedArtist(name)]),
      );
    }
    if (seen.isNotEmpty) {
      await store.put(
        'following_feed',
        jsonEncode({'sites': <String, bool>{}, 'seen': seen}),
      );
    }
    final harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: FakeBooruBackend(
        extraLanguages: {BooruType.gelbooruV2: const DefaultQueryLanguage()},
      ),
      createRuntime: (backend) {
        fake = backend
          ..posts.clear()
          ..posts.add(
            TestPost(
              id: 101,
              tags: const {'cat', 'some_artist'},
              originalImageUrl: 'https://a.test/101.jpg',
            ),
          );
        void page(String site, String query, List<(int, String)> posts) =>
            backend.enqueuePostSuccess(
              siteUrl: site,
              query: query,
              page: 1,
              result: testPostResult([
                for (final (id, artist) in posts)
                  TestPost(
                    id: id,
                    tags: {artist},
                    originalImageUrl: '$site$id.jpg',
                  ),
              ]),
            );
        const b = FakeBooruBackend.siteUrlB;
        page(b, 'some_artist', [(31, 'some_artist')]);
        page(b, '( other ~ some_artist )', [
          (32, 'other'),
          (31, 'some_artist'),
        ]);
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
        miscDataStoreProvider.overrideWithValue(store),
        artistSuggestionsProvider.overrideWith(
          (_) => Stream.value((
            artists: suggestions,
            done: true,
            hasMore: false,
            incomplete: false,
          )),
        ),
        tagExtractorProvider.overrideWith(
          (ref, config) => TagExtractorBuilder(
            siteHost: config.url,
            tagCache: null,
            fetcher: (post, options) => [
              for (final tag in post.tags)
                Tag.noCount(
                  name: tag,
                  category: tag == 'cat'
                      ? TagCategory.general()
                      : TagCategory.artist(),
                ),
            ],
          ),
        ),
      ],
    );
    await harness.waitForListing(postId: 101);
    return harness;
  }

  Future<void> openFeed(WidgetTester tester, HeadlessAppHarness harness) async {
    fake.requests.clear();
    GoRouter.of(tester.element(postGrid().first)).push('/following').ignore();
    await harness.pumpUntilFound(find.byType(FollowingPage));
    await harness.settle();
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(FollowingPage)));

  testWidgets('follows the artist of a post and lists what they post', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).following;

    await openFeed(tester, harness);
    expect(find.text(t.empty), findsOneWidget);
    await tester.binding.handlePopRoute();
    await harness.settle();

    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.follow);
    await harness.pumpUntilFound(
      find.text(t.followed(artist: 'some_artist')),
    );
    await tester.pump(const Duration(seconds: 6));

    await openFeed(tester, harness);
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    // Only the site that is quick to search, and nothing is new at first.
    expect(
      {for (final e in fake.postRequests) e.siteUrl},
      {
        FakeBooruBackend.siteUrlB,
      },
    );
    expect(find.text(t.new_badge), findsNothing);
    expect(
      containerOf(tester).read(followingSettingsProvider).seen.values,
      [31],
    );

    await tester.binding.handlePopRoute();
    await harness.settle();
    await harness.driver.openPostMenu(101);
    await harness.driver.choosePostMenuAction(t.unfollow);
    await harness.pumpUntilFound(
      find.text(t.unfollowed(artist: 'some_artist')),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(jsonDecode(store.get('followed_artists')!), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('asks for several artists at once and marks new posts', (
    tester,
  ) async {
    final site = Uri.parse(FakeBooruBackend.siteUrlB).authority;
    final harness = await mount(
      tester,
      followed: ['other', 'some_artist'],
      seen: {site: 31},
    );
    final t = appStrings(tester).following;

    await openFeed(tester, harness);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    expect(fake.postQueries.first, '( other ~ some_artist )');
    expect(find.text(t.new_badge), findsOneWidget);
    expect(find.text(t.new_posts(n: 1)), findsOneWidget);

    // One artist on their own.
    final chip = find.widgetWithText(FilterChip, 'some artist');
    await tester.ensureVisible(chip);
    await harness.settle();
    await tester.tap(chip);
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    expect(fake.postQueries, contains('some_artist'));

    // Another site can be added.
    await tester.tap(find.byTooltip(t.manage));
    await harness.settle();
    expect(find.text(t.slow_site), findsOneWidget);
    fake.requests.clear();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.ensureVisible(find.text(t.unfollow_short).first);
    await harness.settle();
    await tester.tap(find.text(t.unfollow_short).first);
    await harness.settle();
    expect(
      containerOf(tester).read(followedArtistsProvider).map((e) => e.name),
      ['some_artist'],
    );
    // The feed waits until the user is done.
    expect(fake.postRequests, isEmpty);
    await tester.binding.handlePopRoute();
    await harness.pumpUntil(
      () => fake.postRequests.any((e) => e.siteUrl == FakeBooruBackend.siteUrl),
    );
    expect(fake.postQueries.toSet(), {'some_artist'});
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('suggests artists to follow', (tester) async {
    final harness = await mount(
      tester,
      suggestions: const [
        ArtistSuggestion('some_artist', bookmarks: 4),
        ArtistSuggestion('other', bookmarks: 1),
      ],
    );
    final t = appStrings(tester).following;

    await openFeed(tester, harness);
    await tester.tap(find.widgetWithText(FilledButton, t.suggestions.title));
    await harness.pumpUntilFound(find.byType(SuggestedArtistsPage));
    await harness.settle();
    expect(find.text(t.suggestions.bookmarks(n: 4)), findsOneWidget);

    await tester.tap(find.byTooltip(t.suggestions.dismiss).last);
    await harness.settle();
    expect(find.text('other'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, t.follow_short));
    await harness.settle();
    expect(find.text(t.unfollow_short), findsOneWidget);

    // The feed has the artist after going back.
    await tester.binding.handlePopRoute();
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('has the blacklist bar', (tester) async {
    final site = Uri.parse(FakeBooruBackend.siteUrlB).authority;
    final harness = await mount(
      tester,
      followed: ['other', 'some_artist'],
      seen: {site: 30},
    );
    final strings = appStrings(tester);
    await harness.read(globalBlacklistedTagsProvider.notifier).addTag('other');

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

    GoRouter.of(tester.element(postGrid().first)).push('/following').ignore();
    final bar = find.descendant(
      of: find.byType(FollowingPage),
      matching: find.text(strings.blacklisted_tags.blacklisted_header_title),
    );
    await waitFor(
      () => tiles.evaluate().length == 1 && bar.evaluate().isNotEmpty,
    );
    // The count of new posts is still there.
    expect(
      find.textContaining(strings.following.new_posts(n: 2)),
      findsOneWidget,
    );

    // A tag can be turned off from the bar.
    await tester.tap(bar);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final tag = find.descendant(
      of: find.byType(BlacklistControls),
      matching: find.textContaining('other'),
    );
    await tester.tap(tag.first);
    await waitFor(() => tiles.evaluate().length == 2);

    await tester.tap(find.byTooltip(strings.multi_search.blacklists.title));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(strings.multi_search.blacklists.global), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('searches the feed', (tester) async {
    final harness = await mount(tester, followed: ['other', 'some_artist']);
    final t = appStrings(tester).following;

    await openFeed(tester, harness);
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    final field = find.descendant(
      of: find.byType(LocalSearchBar),
      matching: find.byType(EditableText),
    );

    // By a tag, on the device.
    await tester.tap(field);
    await harness.settle();
    await tester.enterText(field, '-oth');
    await harness.settle();
    await tester.tap(
      find.descendant(
        of: find.byType(FollowingSuggestions),
        matching: find.widgetWithText(ListTile, '1'),
      ),
    );
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    expect(tester.widget<EditableText>(field).controller.text, '-other ');
    expect(find.text(t.search.status(found: 1, loaded: 2)), findsOneWidget);

    // By an artist, which keeps the tags before it.
    await tester.enterText(field, '-other some');
    await harness.settle();
    fake.requests.clear();
    await tester.tap(find.widgetWithText(ListTile, t.search.artist));
    await harness.pumpUntil(() => fake.postQueries.contains('some_artist'));
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    await harness.settle();
    expect(tester.widget<EditableText>(field).controller.text, '-other ');
    expect(find.byType(FollowingSuggestions), findsNothing);
    expect(tiles, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('lists new posts of favorite titles and characters', (
    tester,
  ) async {
    const b = FakeBooruBackend.siteUrlB;
    final harness = await mount(tester, followed: ['some_artist']);
    final t = appStrings(tester);
    void page(String query, List<(int, String)> posts) =>
        fake.enqueuePostSuccess(
          siteUrl: b,
          query: query,
          page: 1,
          result: testPostResult([
            for (final (id, tag) in posts)
              TestPost(id: id, tags: {tag}, originalImageUrl: '$b$id.jpg'),
          ]),
        );
    page('( mikasa ~ naruto_(series) )', [
      (52, 'mikasa'),
      (51, 'naruto_(series)'),
    ]);
    page('mikasa', [(52, 'mikasa')]);

    Future<void> open() async {
      GoRouter.of(
        tester.element(postGrid().first),
      ).push('/following/favorites').ignore();
      await harness.pumpUntilFound(find.byType(FollowingPage));
      await harness.settle();
    }

    await open();
    expect(find.text(t.following.favorites.empty), findsOneWidget);
    final favorites = harness.read(listFavoritesProvider.notifier);
    await favorites.set(
      FavoriteKind.titles,
      const ListFavorite(name: 'Naruto', tag: 'naruto_(series)'),
      isFavorite: true,
    );
    await favorites.set(
      FavoriteKind.characters,
      ListFavorite.character('mikasa'),
      isFavorite: true,
    );
    await harness.pumpUntil(() => tiles.evaluate().length == 2);
    await harness.settle();
    expect(find.widgetWithText(FilterChip, 'Naruto'), findsOneWidget);

    // The feed of artists doesn't take these for seen.
    final settings = harness.read(followingSettingsProvider);
    expect(settings.seen, isEmpty);
    expect(settings.seenFavorites.values, [52]);
    harness.container.invalidate(followingSettingsProvider);
    expect(harness.read(followingSettingsProvider), settings);

    await tester.tap(find.widgetWithText(FilterChip, 'mikasa'));
    await harness.pumpUntil(() => tiles.evaluate().length == 1);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
