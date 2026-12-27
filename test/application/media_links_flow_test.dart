// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/data/bookmark_convert.dart';
import 'package:boorusama/core/configs/config/types.dart';

import '../support/fakes/test_post.dart';
import 'support/app_flow_finders.dart';
import 'support/application_test_store.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

void main() {
  const host = 'https://v.sankakucomplex.com/data';
  final later =
      DateTime.now().add(const Duration(hours: 4)).millisecondsSinceEpoch ~/
      1000;

  TestPost signed(int id, int expiry) => TestPost(
    id: id,
    thumbnailImageUrl: '$host/$id-preview.jpg?e=$expiry&m=$expiry',
    sampleImageUrl: '$host/$id-sample.jpg?e=$expiry&m=$expiry',
    originalImageUrl: '$host/$id.jpg?e=$expiry&m=$expiry',
  );

  final images = <String>[];

  Future<(HeadlessAppHarness, FakeBooruBackend, ApplicationTestStore)> mount(
    WidgetTester tester,
    void Function(FakeBooruBackend backend) setUp,
  ) async {
    late FakeBooruBackend backend;
    late ApplicationTestStore store;
    images.clear();
    final harness = await HeadlessAppHarness.mount(
      tester,
      additionalOverrides: [
        deterministicImageDioOverride(requests: images),
        deterministicFaviconDioOverride(),
      ],
      createRuntime: (b) {
        backend = b;
        store = ApplicationTestStore.withProfiles(b.config);
        setUp(b);
        return b.createRuntime(bookmarkRepository: store.bookmarkRepository);
      },
    );
    return (harness, backend, store);
  }

  testWidgets('renews expired links of bookmarks', (tester) async {
    final (harness, backend, store) = await mount(tester, (backend) {
      backend.posts
        ..clear()
        ..addAll([signed(1, 1000), signed(2, 1000)]);
      // 2 was deleted from the site.
      backend.fullPosts['1'] = signed(1, later);
    });
    await harness.waitForListing(postId: 1);
    final notifier = harness.read(bookmarkProvider.notifier);
    await notifier.addBookmarks(backend.config.auth, backend.posts);

    images.clear();
    await harness.driver.openBookmarks();
    await harness.pumpUntil(
      () => store.bookmarkRepository.bookmarks.any(
        (e) => e.originalUrl.contains('e=$later'),
      ),
      description: 'the links to be renewed',
    );
    await harness.settle();

    final saved = store.bookmarkRepository.bookmarks;
    expect(saved, hasLength(2));
    expect(saved.first.sampleUrl, '$host/1-sample.jpg?e=$later&m=$later');
    expect(saved.last.originalUrl, contains('e=1000'));

    // The same post with yet another signature still counts as bookmarked.
    final state = await harness.read(bookmarkProvider.future);
    expect(
      state.isBookmarked(
        signed(1, later + 60),
        backend.config.auth.booruIdHint,
      ),
      isTrue,
    );

    await harness.driver.openBookmarkDetails(
      postId: 1,
      booruId: saved.first.booruId,
      sourceUrl: saved.first.sourceUrl,
    );
    expect(
      (currentDetailPost(tester) as BookmarkPost).originalImageUrl,
      contains('e=$later'),
    );

    // The other one still can't be shown, until the site has it again.
    final t = appStrings(tester).post.detail;
    final sorted = store.bookmarkRepository.bookmarks;
    expect(sorted.last.postId, 2);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await harness.driver.swipeViewer(next: true);
    if (_postIdOf(tester) != 2) {
      await harness.driver.swipeViewer(next: false);
    }
    expect(_postIdOf(tester), 2);
    await harness.pumpUntilFound(find.text(t.load_failed_retry));
    backend.fullPosts['2'] = signed(2, later);
    await tester.tap(find.text(t.load_failed_retry));
    await harness.pumpUntil(
      () => (currentDetailPost(tester) as BookmarkPost).originalImageUrl
          .contains('2.jpg?e=$later'),
      description: 'the open post to be renewed',
    );
    expect(find.text(t.load_failed_retry), findsNothing);

    await tester.pump(const Duration(seconds: 10));
    // The site answers those with a picture of an error.
    expect(images.where((e) => e.contains('e=1000')), isEmpty);
    expect(images.where((e) => e.contains('e=$later')), isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bookmarks the real file of a post that was listed without it', (
    tester,
  ) async {
    TestPost post(int id, String url) =>
        TestPost(id: id, originalImageUrl: url, thumbnailImageUrl: 'thumb$id');
    final (harness, backend, store) = await mount(tester, (backend) {
      backend.posts
        ..clear()
        ..addAll([post(1, 'guess1'), post(2, 'guess2')]);
      backend.partialPosts.addAll([1, 2]);
      backend.fullPosts['1'] = post(1, 'https://files.test/1.jpeg');
    });
    await harness.waitForListing(postId: 1);

    final notifier = harness.read(bookmarkProvider.notifier);
    int? added;
    await notifier.addBookmarks(
      backend.config.auth,
      backend.posts,
      onSuccess: (count) => added = count,
    );
    // Never the low quality guess.
    expect(added, 1);
    expect(
      store.bookmarkRepository.bookmarks.single.originalUrl,
      'https://files.test/1.jpeg',
    );

    var failed = false;
    await notifier.addBookmark(
      backend.config.auth,
      backend.posts.last,
      onError: () => failed = true,
    );
    expect(failed, isTrue);
    expect(store.bookmarkRepository.bookmarks, hasLength(1));
  });
}

int? _postIdOf(WidgetTester tester) =>
    (currentDetailPost(tester) as BookmarkPost).originalPostId;
