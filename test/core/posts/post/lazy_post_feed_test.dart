// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/posts/post/types.dart';

import '../../../support/fakes/test_post.dart';

void main() {
  late List<int> asked;
  late Map<int, Completer<Post>> answers;
  late LazyPostFeed<Post> feed;

  setUp(() {
    asked = [];
    answers = {};
    feed = LazyPostFeed<Post>(
      FixedPostFeed<Post>(testPostRange(1, 10)),
      needsLoad: (post) => post.id != 4,
      load: (post) {
        asked.add(post.id);
        return (answers[post.id] = Completer()).future;
      },
    );
  });

  PostLoadStatus status(int id) =>
      feed.statusOf(feed.posts.firstWhere((e) => e.id == id));

  test('loads a post and its neighbors once', () async {
    feed.focusedPostId.value = 5;
    // 4 is complete already.
    expect(asked, [5, 6]);
    expect(status(4), PostLoadStatus.ready);
    expect(status(5), PostLoadStatus.loading);

    var changes = 0;
    feed.addListener(() => changes++);
    answers[5]!.complete(TestPost(id: 5, originalImageUrl: 'full'));
    await pumpEventQueue();

    expect(changes, 1);
    expect(status(5), PostLoadStatus.ready);
    expect(feed.posts[4].originalImageUrl, 'full');

    feed.focusedPostId.value = 6;
    feed.focusedPostId.value = 5;
    expect(asked, [5, 6, 7]);
  });

  test('tries again only when asked to', () async {
    feed.focusedPostId.value = 1;
    answers[1]!.completeError('offline');
    await pumpEventQueue();
    expect(status(1), PostLoadStatus.failed);

    feed.focusedPostId.value = 2;
    feed.focusedPostId.value = 1;
    expect(asked.where((e) => e == 1), hasLength(1));

    feed.retry(feed.posts.first);
    expect(status(1), PostLoadStatus.loading);
    expect(asked.where((e) => e == 1), hasLength(2));
  });

  test('ignores answers after it was closed', () async {
    feed.focusedPostId.value = 1;
    feed.dispose();
    answers[1]!.complete(TestPost(id: 1));
    await pumpEventQueue();
  });
}
