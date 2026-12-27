// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter/foundation.dart';

// Project imports:
import 'post.dart';

const _kLoadMoreDistance = 5;

enum PostFeedLoadState { fixed, idle, loading, failed, exhausted }

abstract interface class PostFeed<T extends Post> implements Listenable {
  List<T> get posts;
  ValueNotifier<int?> get focusedPostId;
  PostFeedLoadState get loadState;
  int get page;
  void loadMore();
  void retryLoadMore();
  bool get canGoToNextPage;
  bool get canGoToPreviousPage;
  Future<void> jumpToPage(int page);
  Future<void> goToNextPage();
  Future<void> goToPreviousPage();
}

final class FixedPostFeed<T extends Post> extends ChangeNotifier
    implements PostFeed<T> {
  FixedPostFeed(List<T> posts) : posts = List.unmodifiable(posts);

  @override
  final List<T> posts;

  @override
  final focusedPostId = ValueNotifier<int?>(null);

  @override
  PostFeedLoadState get loadState => PostFeedLoadState.fixed;

  @override
  int get page => 1;

  @override
  void loadMore() {}

  @override
  void retryLoadMore() {}

  @override
  bool get canGoToNextPage => false;

  @override
  bool get canGoToPreviousPage => false;

  @override
  Future<void> jumpToPage(int page) async {}

  @override
  Future<void> goToNextPage() async {}

  @override
  Future<void> goToPreviousPage() async {}
}

enum PostLoadStatus { ready, loading, failed }

/// Completes the posts of another feed once they are about to be seen, for
/// posts that were listed without what is needed to show them.
final class LazyPostFeed<T extends Post> extends ChangeNotifier
    implements PostFeed<T> {
  LazyPostFeed(
    this._source, {
    required bool Function(T post) needsLoad,
    required Future<T> Function(T post) load,
    this.previewUrlOf,
  }) : _needsLoad = needsLoad,
       _load = load {
    _source.addListener(notifyListeners);
    focusedPostId.addListener(_loadAroundFocus);
  }

  final PostFeed<T> _source;
  final bool Function(T post) _needsLoad;
  final Future<T> Function(T post) _load;

  /// What to show in the meantime, if anything.
  final String? Function(T post)? previewUrlOf;

  final _loaded = <int, T>{};
  final _loading = <int>{};
  final _failed = <int>{};
  var _disposed = false;

  @override
  List<T> get posts => [
    for (final post in _source.posts) _loaded[post.id] ?? post,
  ];

  PostLoadStatus statusOf(T post) => switch (post.id) {
    final id when _loaded.containsKey(id) => PostLoadStatus.ready,
    final id when _failed.contains(id) => PostLoadStatus.failed,
    _ => _needsLoad(post) ? PostLoadStatus.loading : PostLoadStatus.ready,
  };

  void retry(T post) {
    if (!_failed.remove(post.id)) return;
    notifyListeners();
    unawaited(_loadPost(post));
  }

  void _loadAroundFocus() {
    final posts = _source.posts;
    final index = posts.indexWhere((e) => e.id == focusedPostId.value);
    if (index < 0) return;

    // The neighbors are likely to be seen next.
    for (final i in [index, index + 1, index - 1]) {
      if (i >= 0 && i < posts.length) unawaited(_loadPost(posts[i]));
    }
  }

  Future<void> _loadPost(T post) async {
    final id = post.id;
    if (_loaded.containsKey(id) ||
        _failed.contains(id) ||
        !_needsLoad(post) ||
        !_loading.add(id)) {
      return;
    }

    try {
      final loaded = await _load(post);
      if (!_disposed) _loaded[id] = loaded;
    } catch (_) {
      if (!_disposed) _failed.add(id);
    } finally {
      _loading.remove(id);
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _source.removeListener(notifyListeners);
    focusedPostId.removeListener(_loadAroundFocus);
    super.dispose();
  }

  @override
  ValueNotifier<int?> get focusedPostId => _source.focusedPostId;

  @override
  PostFeedLoadState get loadState => _source.loadState;

  @override
  int get page => _source.page;

  @override
  void loadMore() => _source.loadMore();

  @override
  void retryLoadMore() => _source.retryLoadMore();

  @override
  bool get canGoToNextPage => _source.canGoToNextPage;

  @override
  bool get canGoToPreviousPage => _source.canGoToPreviousPage;

  @override
  Future<void> jumpToPage(int page) => _source.jumpToPage(page);

  @override
  Future<void> goToNextPage() => _source.goToNextPage();

  @override
  Future<void> goToPreviousPage() => _source.goToPreviousPage();
}

extension PostListFollowX<T extends Post> on List<T> {
  bool hasSamePosts(List<T> next) =>
      next.length == length && indexed.every((e) => next[e.$1].id == e.$2.id);

  int? indexToFollow(List<T> next, int postId) {
    if (hasSamePosts(next)) return null;

    return switch (next.indexWhere((post) => post.id == postId)) {
      -1 => null,
      final index => index,
    };
  }
}

extension PostFeedLoadMoreX on PostFeed<Post> {
  void loadMoreNear({required int index, required int length}) {
    if (loadState == PostFeedLoadState.idle &&
        length - index <= _kLoadMoreDistance) {
      loadMore();
    }
  }
}

extension PostFeedCastX on PostFeed<Post> {
  PostFeed<R> cast<R extends Post>() => switch (this) {
    final PostFeed<R> feed => feed,
    _ => _CastPostFeed<R>(this),
  };
}

@immutable
final class _CastPostFeed<R extends Post> implements PostFeed<R> {
  const _CastPostFeed(this._source);

  final PostFeed<Post> _source;

  @override
  List<R> get posts => _source.posts.cast<R>();

  @override
  ValueNotifier<int?> get focusedPostId => _source.focusedPostId;

  @override
  PostFeedLoadState get loadState => _source.loadState;

  @override
  int get page => _source.page;

  @override
  void loadMore() => _source.loadMore();

  @override
  void retryLoadMore() => _source.retryLoadMore();

  @override
  bool get canGoToNextPage => _source.canGoToNextPage;

  @override
  bool get canGoToPreviousPage => _source.canGoToPreviousPage;

  @override
  Future<void> jumpToPage(int page) => _source.jumpToPage(page);

  @override
  Future<void> goToNextPage() => _source.goToNextPage();

  @override
  Future<void> goToPreviousPage() => _source.goToPreviousPage();

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);

  @override
  bool operator ==(Object other) =>
      other is _CastPostFeed<R> && identical(other._source, _source);

  @override
  int get hashCode => Object.hash(R, identityHashCode(_source));
}
