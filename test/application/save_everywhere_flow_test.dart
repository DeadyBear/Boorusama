// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/account_sync/providers.dart';
import 'package:boorusama/core/account_sync/types.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/save_everywhere/providers.dart';
import 'package:boorusama/core/save_everywhere/widgets.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _shared = '0cc175b9c0f1b6a831c399e269772661';
const _single = '92eb5ffee6ae2fec3ad71c777531578f';

TestPost _post(int id, String host, String md5) => TestPost(
  id: id,
  md5: md5,
  originalImageUrl: 'https://$host/$id.jpg',
);

void main() {
  late MemoryBookmarkRepository bookmarks;
  late Set<(String, int)> liked;

  Future<HeadlessAppHarness> mount(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    bookmarks = MemoryBookmarkRepository();
    liked = {};
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.posts
          ..clear()
          ..addAll([
            _post(1, 'a.test', _shared),
            _post(2, 'a.test', _single),
          ]);
        return backend.createRuntime(
          configs: [backend.config, backend.configB],
          bookmarkRepository: bookmarks,
        );
      },
      additionalOverrides: [
        booruLoginDetailsProvider.overrideWith(
          (ref, config) => DefaultBooruLoginDetails(
            login: 'user',
            apiKey: 'key',
            url: config.url,
          ),
        ),
        favoriteRepoProvider.overrideWith(
          (ref, config) => FavoriteRepositoryBuilder(
            add: (id) async {
              liked.add((config.url, id));
              return AddFavoriteStatus.success;
            },
            remove: (id) async => liked.remove((config.url, id)),
            isFavorited: (post) => false,
            filter: (ids) async => const [],
            canFavorite: () => true,
          ),
        ),
        syncSiteProvider.overrideWith(
          (ref, config) => config.url == FakeBooruBackend.siteUrlB
              ? _OtherSite(BooruSyncSite(ref, config))
              : BooruSyncSite(ref, config),
        ),
      ],
    );
    await harness.waitForListing(postId: 1);
    return harness;
  }

  Future<void> choose(
    HeadlessAppHarness harness,
    int post,
    String label,
  ) async {
    await harness.driver.openPostMenu(post);
    await harness.driver.choosePostMenuAction(label);
  }

  Iterable<int?> bookmarkIds() => bookmarks.bookmarks.map((e) => e.postId);

  testWidgets('asks for the sites once, then saves here and there', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).save_everywhere;

    await choose(harness, 1, t.title);
    await harness.pumpUntilFound(find.byType(SaveEverywhereSheet));
    await harness.settle();
    expect(liked, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, t.save_now));
    await harness.pumpUntil(
      () => liked.length == 2 && bookmarks.bookmarks.length == 2,
    );
    expect(liked, {
      (FakeBooruBackend.siteUrl, 1),
      (FakeBooruBackend.siteUrlB, 11),
    });
    expect(bookmarkIds(), unorderedEquals([1, 11]));
    await harness.settle();
    expect(find.textContaining('Headless Booru B'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));

    // The image isn't on the other site.
    await choose(harness, 2, t.title);
    await harness.pumpUntil(
      () => find
          .textContaining(t.missing(sites: 'Headless Booru B'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.byType(SaveEverywhereSheet), findsNothing);
    expect(liked, contains((FakeBooruBackend.siteUrl, 2)));
    expect(liked, hasLength(3));
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('checks where an image is bookmarked', (tester) async {
    final harness = await mount(tester);
    final t = appStrings(tester).bookmark_check;
    final sheet = find.byType(BookmarkCheckSheet);
    Future<void> close() async {
      await tester.binding.handlePopRoute();
      await harness.settle();
      expect(sheet, findsNothing);
    }

    // The other site has the image, so it can be bookmarked there.
    await choose(harness, 1, t.entry);
    await harness.pumpUntilFound(sheet);
    await harness.pumpUntil(
      () => find.textContaining('${t.not_bookmarked}\n').evaluate().length == 2,
    );
    expect(find.text(t.bookmarked_on(n: 0)), findsOneWidget);
    // The first site can't tell, as the app only asks some of them.
    await harness.pumpUntilFound(find.textContaining(t.unknown_like));
    await tester.tap(find.widgetWithText(OutlinedButton, t.add).last);
    await harness.pumpUntilFound(find.textContaining('${t.bookmarked}\n'));
    expect(bookmarkIds(), [11]);
    expect(find.text(t.bookmarked_on(n: 1)), findsOneWidget);
    await close();

    // Known from the bookmark itself the next time.
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final siteB = container
        .read(booruConfigProvider)
        .firstWhere((e) => e.url == FakeBooruBackend.siteUrlB);
    final other = container.read(syncSiteProvider(siteB)) as _OtherSite;
    final lookups = other.lookups;
    other.liked = true;
    await choose(harness, 1, t.entry);
    await harness.pumpUntilFound(find.textContaining('${t.bookmarked}\n'));
    await harness.pumpUntilFound(
      find.text('${t.bookmarked_on(n: 1)}\n${t.liked_on(n: 1)}'),
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Headless Booru B'),
        matching: find.text('${t.bookmarked}\n${t.liked}'),
      ),
      findsOneWidget,
    );
    expect(other.lookups, lookups);
    await close();

    await choose(harness, 2, t.entry);
    await harness.pumpUntilFound(find.text(t.missing));
    await close();
    expect(liked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only asks the chosen sites, and not about likes', (
    tester,
  ) async {
    final harness = await mount(tester);
    final t = appStrings(tester).bookmark_check;
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final siteB = container
        .read(booruConfigProvider)
        .firstWhere((e) => e.url == FakeBooruBackend.siteUrlB);
    final other = container.read(syncSiteProvider(siteB)) as _OtherSite;

    await choose(harness, 1, t.entry);
    await harness.pumpUntilFound(find.textContaining(t.unknown_like));
    await tester.tap(find.byTooltip(t.options));
    await harness.settle();
    await tester.tap(find.text(t.include_likes));
    await harness.pumpUntil(
      () => find.text(t.not_bookmarked).evaluate().length == 2,
    );
    expect(find.textContaining(t.unknown_like), findsNothing);

    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Headless Booru B'),
    );
    await harness.pumpUntil(
      () => find.text(t.not_bookmarked).evaluate().length == 1,
    );
    await tester.binding.handlePopRoute();
    await harness.settle();

    // Remembered for other images, without asking the site.
    final lookups = other.lookups;
    await choose(harness, 2, t.entry);
    await harness.pumpUntilFound(find.text(t.not_bookmarked));
    await harness.settle();
    expect(find.text('Headless Booru B'), findsNothing);
    expect(other.lookups, lookups);
    await tester.binding.handlePopRoute();
    await harness.settle();

    // A bookmark there is still pointed out.
    await other.bookmark(_post(11, 'b.test', _shared));
    await choose(harness, 1, t.entry);
    await harness.pumpUntilFound(find.text(t.bookmarked));
    expect(find.text('Headless Booru B'), findsOneWidget);
    expect(other.lookups, lookups);
    expect(tester.takeException(), isNull);
  });

  testWidgets('marks images that are bookmarked on another site', (
    tester,
  ) async {
    final harness = await mount(tester);
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final t = appStrings(tester).bookmark_check;
    Finder mark(int id) => find.descendant(
      of: postTile(id),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == t.bookmarked_on(n: 1),
      ),
    );
    final siteB = container
        .read(booruConfigProvider)
        .firstWhere((e) => e.url == FakeBooruBackend.siteUrlB);

    // On this site there is nothing to point out.
    await choose(harness, 2, appStrings(tester).post.detail.add_to_bookmark);
    await container
        .read(syncSiteProvider(siteB))
        .bookmark(_post(11, 'b.test', _shared));
    await harness.pumpUntilFound(mark(1));
    await harness.settle();
    expect(mark(2), findsNothing);

    await container
        .read(markOtherBookmarksProvider.notifier)
        .set(enabled: false);
    await harness.settle();
    expect(mark(1), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('saves on other sites by itself when turned on', (tester) async {
    final harness = await mount(tester);
    final post = appStrings(tester).post;
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final settings = container.read(saveEverywhereSettingsProvider.notifier);

    // Off by default.
    await choose(harness, 1, post.detail.add_to_bookmark);
    await tester.pump(const Duration(seconds: 6));
    expect(bookmarkIds(), [1]);

    await settings.save(const SaveEverywhereSettings(automatic: true));
    final siteB = container
        .read(booruConfigProvider)
        .firstWhere((e) => e.url == FakeBooruBackend.siteUrlB);
    final other = container.read(syncSiteProvider(siteB)) as _OtherSite;
    // Tried again when the site asks to slow down.
    other.failures.add(
      const SyncFailure(
        SyncFailureReason.rateLimited,
        retryAfter: Duration(seconds: 2),
      ),
    );
    await choose(harness, 1, post.action.favorite);
    await tester.pump(const Duration(seconds: 3));
    await harness.pumpUntil(
      () => liked.length == 2 && bookmarks.bookmarks.length == 2,
    );
    expect(liked, contains((FakeBooruBackend.siteUrlB, 11)));
    expect(other.lookups, 2);

    // Unliking only affects this site.
    await tester.pump(const Duration(seconds: 6));
    await choose(harness, 1, post.action.unfavorite);
    await tester.pump(const Duration(seconds: 6));
    expect(liked, {(FakeBooruBackend.siteUrlB, 11)});
  });

  testWidgets('skips sites that are turned off', (tester) async {
    final harness = await mount(tester);
    final container = ProviderScope.containerOf(
      tester.element(postGrid().first),
    );
    final notifier = container.read(saveEverywhereSettingsProvider.notifier);
    await notifier.save(const SaveEverywhereSettings(automatic: true));
    await notifier.toggleSite(
      container
          .read(booruConfigProvider)
          .firstWhere((e) => e.url == FakeBooruBackend.siteUrlB),
    );

    await choose(harness, 1, appStrings(tester).post.detail.add_to_bookmark);
    await tester.pump(const Duration(seconds: 6));
    expect(bookmarkIds(), [1]);
  });
}

/// Finds the shared image as post 11.
class _OtherSite implements SyncSite {
  _OtherSite(this._site);

  final SyncSite _site;
  final failures = <SyncFailure>[];
  var lookups = 0;
  bool? liked;

  @override
  Future<Map<String, Post>> findByMd5(List<String> md5s) async {
    lookups++;
    if (failures.isNotEmpty) throw failures.removeLast();
    return {
      if (md5s.contains(_shared)) _shared: _post(11, 'b.test', _shared),
    };
  }

  @override
  int get id => _site.id;

  @override
  Duration get pace => const Duration(milliseconds: 100);

  @override
  int get lookupBatchSize => 1;

  @override
  Future<List<SyncItem>> likes(int page) => _site.likes(page);

  @override
  Future<List<SyncItem>> bookmarks() => _site.bookmarks();

  @override
  Future<String?> md5Of(int postId) => _site.md5Of(postId);

  @override
  Future<bool?> isLiked(Post post) async => liked;

  @override
  Future<void> like(Post post) => _site.like(post);

  @override
  Future<void> bookmark(Post post) => _site.bookmark(post);
}
