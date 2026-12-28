// Dart imports:
import 'dart:async';
import 'dart:typed_data';

// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart' show SnackBarAction;

// Project imports:
import 'package:boorusama/core/account_sync/providers.dart';
import 'package:boorusama/core/account_sync/types.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/image_search/providers.dart';
import 'package:boorusama/core/image_search/types.dart';
import 'package:boorusama/core/multi_search/providers.dart';
import 'package:boorusama/core/multi_search/src/multi_search_post.dart';
import 'package:boorusama/core/multi_search/src/multi_search_sites.dart';
import 'package:boorusama/core/multi_search/widgets.dart';
import 'package:boorusama/core/widgets/widgets.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/save_everywhere/providers.dart';

import '../support/boorusama_test_runtime.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _shared = '0cc175b9c0f1b6a831c399e269772661';
const _single = '92eb5ffee6ae2fec3ad71c777531578f';

TestPost _post(int id, String host, [String md5 = '']) => TestPost(
  id: id,
  md5: md5,
  originalImageUrl: 'https://$host/$id.jpg',
  thumbnailImageUrl: 'https://$host/$id-thumb.jpg',
  sampleImageUrl: 'https://$host/$id-sample.jpg',
);

const _thirdUrl = 'https://third.booru.test/';

final _tiles = find.byType(MultiSearchGridItem);

void main() {
  late MemoryBookmarkRepository bookmarks;
  late MemoryDownloadService downloads;
  late Set<(String, int)> liked;
  _ThirdSite? third;

  Future<HeadlessAppHarness> openSearch(
    WidgetTester tester, {
    List<ImageMatch>? imageMatches,
    bool samePicture = true,
    void Function(FakeBooruBackend backend)? setUp,
    bool withThirdSite = false,
  }) async {
    final store = MemoryMiscDataStore();
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    bookmarks = MemoryBookmarkRepository();
    downloads = MemoryDownloadService();
    liked = {};
    third = null;
    final harness = await HeadlessAppHarness.mount(
      tester,
      createRuntime: (backend) {
        backend.imageMatches = imageMatches;
        setUp?.call(backend);
        void page(String site, String query, List<Post> posts) =>
            backend.enqueuePostSuccess(
              siteUrl: site,
              query: query,
              page: 1,
              result: testPostResult(posts),
            );
        page(FakeBooruBackend.siteUrl, 'cat', [
          _post(1, 'a.test', _shared),
          _post(2, 'a.test', _single),
        ]);
        page(FakeBooruBackend.siteUrlB, 'cat', [
          _post(1, 'b.test'),
          _post(9, 'b.test', _shared),
        ]);
        page(FakeBooruBackend.siteUrlB, 'md5:$_single', [
          _post(77, 'b.test', _single),
        ]);
        if (withThirdSite) {
          final searched = [backend.config.id, backend.configB.id];
          unawaited(store.put(kMultiSearchSitesKey, '$searched'));
        }
        return backend.createRuntime(
          configs: [
            backend.config,
            backend.configB,
            if (withThirdSite)
              BooruConfig.fromJson({
                ...backend.config.toJson(),
                'id': 3,
                'url': _thirdUrl,
                'name': 'Third',
              }),
          ],
          // The third one isn't searched.
          miscDataStore: store,
          bookmarkRepository: bookmarks,
          downloadService: downloads,
        );
      },
      additionalOverrides: [
        imageQueryProvider.overrideWith(
          (ref, _) async => (images: [Uint8List(1)], md5: null),
        ),
        syncSiteProvider.overrideWith(
          (ref, config) => config.url == _thirdUrl
              ? third = _ThirdSite(BooruSyncSite(ref, config))
              : BooruSyncSite(ref, config),
        ),
        samePictureProvider.overrideWithValue((_, _) async => samePicture),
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
      ],
    );
    await harness.waitForListing(postId: 101);
    final router = GoRouter.of(tester.element(postGrid().first));
    router.push('/multi_search?$kInitialQueryKey=cat').ignore();
    await harness.pumpUntil(
      () => _tiles.evaluate().length == 3,
      description: 'three combined results',
    );
    await harness.settle();
    return harness;
  }

  Future<void> choose(
    WidgetTester tester,
    HeadlessAppHarness harness,
    int index,
    String label,
  ) async {
    await tester.longPress(_tiles.at(index));
    await tester.pump();
    await harness.pumpUntilFound(find.byType(KurumiContextMenuTile));
    await harness.settle();
    await harness.driver.choosePostMenuAction(label);
  }

  testWidgets('likes every copy, and finds the ones not in the results', (
    tester,
  ) async {
    final harness = await openSearch(tester);
    final t = appStrings(tester).post.action;

    await choose(tester, harness, 0, t.favorite);
    await harness.pumpUntil(() => liked.length == 2);
    expect(liked, {
      (FakeBooruBackend.siteUrl, 1),
      (FakeBooruBackend.siteUrlB, 9),
    });

    // The third result is only in the first site's results.
    await choose(tester, harness, 2, t.favorite);
    await harness.pumpUntil(() => liked.length == 4);
    expect(liked, contains((FakeBooruBackend.siteUrlB, 77)));

    await choose(tester, harness, 0, t.unfavorite);
    await harness.pumpUntil(() => liked.length == 2);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('bookmarks and unbookmarks every copy', (tester) async {
    final harness = await openSearch(tester);
    final t = appStrings(tester).post.detail;

    await choose(tester, harness, 0, t.add_to_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 2);
    expect(bookmarks.bookmarks.map((e) => e.originalUrl).toSet(), {
      'https://a.test/1.jpg',
      'https://b.test/9.jpg',
    });

    await choose(tester, harness, 0, t.remove_from_bookmark);
    await harness.pumpUntil(() => bookmarks.bookmarks.isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('downloads one copy and saves the image on both sites', (
    tester,
  ) async {
    final harness = await openSearch(tester);

    await choose(tester, harness, 0, appStrings(tester).download.download);
    await harness.pumpUntil(
      () => liked.length == 2 && bookmarks.bookmarks.length == 2,
    );
    expect(downloads.requests, hasLength(1));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('downloads without liking or bookmarking when turned off', (
    tester,
  ) async {
    final harness = await openSearch(tester);
    final download = appStrings(tester).download.download;

    await harness.read(likeOnDownloadProvider.notifier).set(enabled: false);
    await choose(tester, harness, 0, download);
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 2);
    await tester.pump(const Duration(seconds: 6));

    await harness.read(bookmarkOnDownloadProvider.notifier).set(enabled: false);
    await choose(tester, harness, 2, download);
    await harness.pumpUntil(() => downloads.requests.length == 2);
    await tester.pump(const Duration(seconds: 6));

    expect(bookmarks.bookmarks, hasLength(2));
    expect(liked, isEmpty);
  });

  group('bigger copies', () {
    ImageMatch match(int id, double width, double height) => (
      post: TestPost(
        id: id,
        width: width,
        height: height,
        originalImageUrl: 'https://a.test/$id.jpg',
      ),
      similarity: 90,
    );
    final matches = [
      // The same size, another shape, and two that fit.
      match(60, 100, 100),
      match(61, 900, 300),
      match(62, 200, 200),
      match(63, 400, 401),
    ];

    Future<String> download(
      WidgetTester tester, {
      bool samePicture = true,
      bool enabled = true,
    }) async {
      final harness = await openSearch(
        tester,
        imageMatches: matches,
        samePicture: samePicture,
      );
      await harness
          .read(findBiggerCopiesProvider.notifier)
          .set(enabled: enabled);
      await choose(tester, harness, 0, appStrings(tester).download.download);
      // The image that was picked is still the one that is saved.
      await harness.pumpUntil(
        () => liked.length == 2 && bookmarks.bookmarks.length == 2,
      );
      expect(liked, contains((FakeBooruBackend.siteUrl, 1)));
      await tester.pump(const Duration(seconds: 6));
      return Uri.parse(downloads.requests.single.url).pathSegments.last;
    }

    testWidgets('are downloaded instead', (tester) async {
      expect(await download(tester), '63.jpg');
    });

    testWidgets('are not if they show something else', (tester) async {
      expect(await download(tester, samePicture: false), '1.jpg');
    });

    testWidgets('are not when turned off', (tester) async {
      expect(await download(tester, enabled: false), '1.jpg');
    });
  });

  testWidgets('likes from the viewer, and hides an image from every site', (
    tester,
  ) async {
    final harness = await openSearch(tester);

    await tester.tap(_tiles.first);
    await tester.pump();
    await harness.pumpUntilFound(find.byType(MultiSearchPostToolbar));
    await harness.settle();

    await tester.tap(
      find.byTooltip(appStrings(tester).post.action.favorite).hitTestable(),
    );
    await harness.pumpUntil(() => liked.length == 2);
    await harness.driver.goBack();
    await harness.settle();

    // The test font is too wide for the hidden posts header on a phone.
    tester.view.reset();
    await harness.settle();
    await choose(tester, harness, 0, appStrings(tester).post.action.hide);
    await harness.pumpUntil(() => _tiles.evaluate().length == 2);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('loads the files of posts that were listed without them', (
    tester,
  ) async {
    late FakeBooruBackend backend;
    final harness = await openSearch(
      tester,
      setUp: (b) {
        backend = b;
        b.partialPosts.addAll([1, 2]);
        b.fullPosts['1'] = _post(1, 'files.b.test');
      },
    );
    MultiSearchPost shown() => currentDetailPost(tester) as MultiSearchPost;

    await tester.tap(_tiles.first);
    await tester.pump();
    await harness.pumpUntilFound(find.byType(MultiSearchPostToolbar));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The other site listed all of it, so nothing is loaded for this one.
    expect(shown().originalImageUrl, 'https://b.test/9.jpg');
    expect(shown().copies.all, hasLength(2));
    expect(backend.fetchedPosts.where((id) => id == '1'), hasLength(1));

    await harness.driver.swipeViewer(next: true);
    await harness.pumpUntil(
      () => shown().originalImageUrl == 'https://files.b.test/1.jpg',
      description: 'the full post',
    );
    expect(
      shown().copies.all.single.post.originalImageUrl,
      'https://files.b.test/1.jpg',
    );

    final t = appStrings(tester).post.detail;
    await harness.driver.swipeViewer(next: true);
    await harness.pumpUntilFound(find.text(t.load_failed_retry));
    backend.fullPosts['2'] = _post(2, 'files.a.test', _single);
    await tester.tap(find.text(t.load_failed_retry));
    await harness.pumpUntil(
      () => shown().originalImageUrl == 'https://files.a.test/2.jpg',
      description: 'the full post after trying again',
    );
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('likes, bookmarks and hides several images at once', (
    tester,
  ) async {
    final harness = await openSearch(tester);
    final t = appStrings(tester);

    Future<void> selectTwo() async {
      await choose(tester, harness, 0, t.generic.action.select);
      await tester.tap(_tiles.at(2));
      await harness.settle();
    }

    await selectTwo();
    // Tapping selects instead of opening the image.
    expect(find.byType(MultiSearchPostToolbar), findsNothing);
    await choose(tester, harness, 2, t.post.action.favorite);
    await tester.pump(const Duration(seconds: 2));
    await harness.pumpUntil(() => liked.length == 4);
    expect(find.byType(MultiSelectionActionBar), findsNothing);
    await tester.pump(const Duration(seconds: 6));

    await selectTwo();
    await choose(tester, harness, 2, t.post.detail.add_to_bookmark);
    await tester.pump(const Duration(seconds: 1));
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 4);
    await tester.pump(const Duration(seconds: 6));

    // The test font is too wide for the hidden posts header on a phone.
    tester.view.reset();
    await harness.settle();
    await selectTwo();
    await tester.tap(
      find.widgetWithText(MultiSelectButton, t.post.bulk.hide),
    );
    await harness.pumpUntil(() => _tiles.evaluate().length == 1);
    await harness.pumpUntilFound(find.byType(SnackBarAction));
    await harness.settle();
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await harness.pumpUntil(() => _tiles.evaluate().length == 3);
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });

  group('sites of save everywhere', () {
    testWidgets('are added to the searched ones', (tester) async {
      final harness = await openSearch(tester, withThirdSite: true);
      final t = appStrings(tester).post;
      final settings = harness.read(saveEverywhereSettingsProvider.notifier);
      Iterable<String> urls() => bookmarks.bookmarks.map((e) => e.originalUrl);

      // Not unless it's automatic.
      await settings.save(const SaveEverywhereSettings(likes: false));
      await choose(tester, harness, 0, t.detail.add_to_bookmark);
      await tester.pump(const Duration(seconds: 6));
      expect(urls(), hasLength(2));
      await choose(tester, harness, 0, t.detail.remove_from_bookmark);
      await tester.pump(const Duration(seconds: 6));
      expect(urls(), isEmpty);

      await settings.save(
        const SaveEverywhereSettings(likes: false, automatic: true),
      );
      await choose(tester, harness, 0, t.detail.add_to_bookmark);
      await tester.pump(const Duration(seconds: 6));
      // Each site once, even though the searched ones are chosen there too.
      expect(urls(), [
        'https://a.test/1.jpg',
        'https://b.test/9.jpg',
        'https://third.test/31.jpg',
      ]);
      expect(liked, isEmpty);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('get several images in one go, and follow the switches', (
      tester,
    ) async {
      final harness = await openSearch(tester, withThirdSite: true);
      final t = appStrings(tester);
      await harness
          .read(saveEverywhereSettingsProvider.notifier)
          .save(const SaveEverywhereSettings(automatic: true));
      await harness
          .read(bookmarkOnDownloadProvider.notifier)
          .set(enabled: false);

      Future<void> downloadTwo() async {
        await choose(tester, harness, 0, t.generic.action.select);
        await tester.tap(_tiles.at(2));
        await harness.settle();
        await tester.tap(
          find.widgetWithText(MultiSelectButton, t.download.download),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
      }

      await downloadTwo();
      expect(liked, contains((_thirdUrl, 31)));
      expect(liked, contains((FakeBooruBackend.siteUrlB, 77)));
      expect(third!.lookups, [
        [_shared, _single],
      ]);
      expect(bookmarks.bookmarks, isEmpty);

      await harness.read(likeOnDownloadProvider.notifier).set(enabled: false);
      liked.clear();
      await downloadTwo();
      expect(downloads.requests, hasLength(4));
      expect(third!.lookups, hasLength(1));
      expect(liked, isEmpty);
    });
  });

  testWidgets('downloads one copy of each selected image', (tester) async {
    final harness = await openSearch(tester);
    final t = appStrings(tester);

    await choose(tester, harness, 0, t.generic.action.select);
    await tester.tap(_tiles.at(1));
    await harness.settle();
    await tester.tap(
      find.widgetWithText(MultiSelectButton, t.download.download),
    );
    await harness.pumpUntil(() => downloads.requests.length == 2);
    await tester.pump(const Duration(seconds: 2));
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 3);
    expect(downloads.requests.map((e) => e.url), {
      '${FakeBooruBackend.siteUrl}posts/1.jpg',
      '${FakeBooruBackend.siteUrlB}posts/1.jpg',
    });
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('has buttons on each image, which can be changed', (
    tester,
  ) async {
    final harness = await openSearch(tester);
    final t = appStrings(tester);
    Finder button(String name) => find.descendant(
      of: _tiles.first,
      matching: find.byTooltip(name),
    );

    // Favorite is the only one at first.
    expect(button(t.post.action.bookmark), findsNothing);
    await tester.tap(button(t.post.action.favorite));
    await harness.pumpUntil(() => liked.length == 2);
    await harness.settle();
    expect(find.byType(MultiSearchPostToolbar), findsNothing);
    await tester.tap(button(t.post.action.favorite));
    await harness.pumpUntil(() => liked.isEmpty);
    await tester.pump(const Duration(seconds: 6));

    final container = ProviderScope.containerOf(tester.element(_tiles.first));
    final settings = container.read(
      multiSearchThumbnailActionsProvider.notifier,
    );
    final title = find.text(t.multi_search.thumbnail_buttons.title);
    await tester.dragUntilVisible(
      title,
      find.byType(ListView).first,
      const Offset(-100, 0),
    );
    await tester.ensureVisible(title);
    await harness.settle();
    await tester.tap(title);
    await harness.settle();
    expect(find.byType(MultiSearchThumbnailSheet), findsOneWidget);
    await settings.setSecond(MultiSearchThumbnailAction.bookmark);
    await settings.setFirst(MultiSearchThumbnailAction.bookmark);
    expect(container.read(multiSearchThumbnailActionsProvider), [
      MultiSearchThumbnailAction.bookmark,
    ]);
    await settings.setSecond(MultiSearchThumbnailAction.hide);
    // It is still there after a restart.
    container.invalidate(multiSearchThumbnailActionsProvider);
    expect(container.read(multiSearchThumbnailActionsProvider), [
      MultiSearchThumbnailAction.bookmark,
      MultiSearchThumbnailAction.hide,
    ]);
    await tester.binding.handlePopRoute();
    await harness.settle();

    await tester.tap(button(t.post.action.bookmark));
    await harness.pumpUntil(() => bookmarks.bookmarks.length == 2);
    await tester.pump(const Duration(seconds: 6));

    // The test font is too wide for the hidden posts header on a phone.
    tester.view.reset();
    await harness.settle();
    await tester.tap(button(t.post.action.hide));
    await harness.pumpUntil(() => _tiles.evaluate().length == 2);
    await tester.pump(const Duration(seconds: 6));
    expect(tester.takeException(), isNull);
  });
}

class _ThirdSite implements SyncSite {
  _ThirdSite(this._site);

  final SyncSite _site;
  final lookups = <List<String>>[];

  @override
  Future<Map<String, Post>> findByMd5(List<String> md5s) async {
    lookups.add(md5s);
    return {
      if (md5s.contains(_shared)) _shared: _post(31, 'third.test', _shared),
    };
  }

  @override
  int get id => _site.id;

  @override
  Duration get pace => const Duration(milliseconds: 100);

  @override
  int get lookupBatchSize => 10;

  @override
  Future<List<SyncItem>> likes(int page) => _site.likes(page);

  @override
  Future<List<SyncItem>> bookmarks() => _site.bookmarks();

  @override
  Future<String?> md5Of(int postId) => _site.md5Of(postId);

  @override
  Future<bool?> isLiked(Post post) async => null;

  @override
  Future<void> like(Post post) => _site.like(post);

  @override
  Future<void> bookmark(Post post) => _site.bookmark(post);
}
