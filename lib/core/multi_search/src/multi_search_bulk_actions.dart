// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../bookmarks/providers.dart';
import '../../configs/config/types.dart';
import '../../downloads/downloader/providers.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/selection/providers.dart';
import 'best_copy.dart';
import 'multi_search_actions.dart';
import 'multi_search_post.dart';

/// Finding the other copies takes requests too.
const _kBookmarkPace = Duration(milliseconds: 400);

/// More images than this are downloaded without looking for bigger copies.
const _kMaxSearches = 20;

final multiSearchBulkActionsProvider = Provider<MultiSearchBulkActions>(
  MultiSearchBulkActions.new,
);

/// Actions on every copy of several images.
class MultiSearchBulkActions {
  MultiSearchBulkActions(this._ref);

  final Ref _ref;

  MultiSearchActions get _actions => _ref.read(multiSearchActionsProvider);
  BulkFeedback get _feedback => _ref.read(bulkFeedbackProvider);

  /// Downloads the best copies, then saves the images the way the user wants
  /// for downloads.
  Future<void> download(List<MultiSearchPost> posts) async {
    final downloaded = <MultiSearchPost>[];

    final copies = await _bestCopies(posts);

    for (final group in posts.groupListsBy((e) => copies[e]!.site.id).values) {
      final site = copies[group.first]!.site;
      final started = await _ref
          .read(
            downloadNotifierProvider(
              _ref.read(
                downloadNotifierParamsProvider((site.auth, site.download)),
              ),
            ).notifier,
          )
          .bulkDownload(
            // Two of them can turn out to be the same picture.
            {
              for (final post in group)
                copies[post]!.post.id: copies[post]!.post,
            }.values.toList(),
            savePosts: false,
          );
      final ids = {for (final post in started) post.id};
      downloaded.addAll(group.where((e) => ids.contains(copies[e]!.post.id)));
    }

    final likes = _ref.read(likeOnDownloadProvider);
    if (!likes && !_ref.read(bookmarkOnDownloadProvider)) return;

    final result = await _onEach(
      downloaded,
      _actions.saveDownloaded,
      pace: likes ? kLikePace : _kBookmarkPace,
    );
    if (result.failedSites.isNotEmpty) _showFailed(result.failedSites);
    _actions.saveDownloadedElsewhere(result.saved);
  }

  Future<Map<MultiSearchPost, PostCopy>> _bestCopies(
    List<MultiSearchPost> posts,
  ) async {
    final finder = _ref.read(bestCopyFinderProvider);
    // Nothing is downloaded until all of them are looked up.
    if (posts.length > _kMaxSearches || !posts.any(finder.canSearch)) {
      return {for (final post in posts) post: finder.knownBest(post)};
    }

    _feedback.show((t) => t.multi_search.bigger_copies.searching);
    final copies = <MultiSearchPost, PostCopy>{};
    for (final post in posts) {
      copies[post] = await finder.find(post);
    }
    final bigger = copies.entries
        .where((e) => !e.key.copies.all.contains(e.value))
        .length;
    if (bigger > 0) {
      _feedback.show((t) => t.multi_search.bigger_copies.found_many(n: bigger));
    }
    return copies;
  }

  Future<void> like(List<MultiSearchPost> posts) async {
    _feedback.show((t) => t.post.bulk.liking(n: posts.length));

    final result = await _onEach(posts, _actions.favorite, pace: kLikePace);
    if (result.saved.isEmpty && result.failedSites.isEmpty) {
      _feedback.show((t) => t.multi_search.login_to_like);
    } else if (result.failedSites.isNotEmpty) {
      _showFailed(result.failedSites);
    } else {
      _feedback.show((t) => t.post.bulk.liked(n: result.saved.length));
    }
    _actions.saveElsewhere(result.saved);
  }

  Future<void> bookmark(List<MultiSearchPost> posts) async {
    _feedback.show((t) => t.post.bulk.bookmarking(n: posts.length));

    final result = await _onEach(
      posts,
      _actions.saveBookmark,
      pace: _actions.likesOnBookmark ? kLikePace : _kBookmarkPace,
    );
    if (result.failedSites.isNotEmpty) {
      _showFailed(result.failedSites);
    } else {
      _feedback.show((t) => t.post.bulk.bookmarked(n: result.saved.length));
    }
    _actions.saveElsewhere(result.saved);
  }

  Future<void> removeBookmarks(List<MultiSearchPost> posts) async {
    final saved = await _actions.bookmarksOf(posts);
    final context = _feedback.context;
    if (context == null || !context.mounted || saved.isEmpty) return;

    await _ref.read(bookmarkProvider.notifier).removeWithUndo(context, saved);
  }

  void setHidden(List<MultiSearchPost> posts, {required bool hidden}) {
    final ids = <String, Set<int>>{};
    for (final post in posts) {
      for (final copy in post.copies.all) {
        (ids[copy.site.auth.hiddenPostsSite] ??= {}).add(copy.post.id);
      }
    }
    // Posts that were hidden before stay that way after an undo.
    final added = {
      for (final MapEntry(key: site, value: posts) in ids.entries)
        site: posts.where((id) => !_hiddenOn(site).isHidden(id)).toSet(),
    };

    for (final MapEntry(key: site, value: posts) in ids.entries) {
      unawaited(
        hidden
            ? _hiddenOn(site).hideAll(posts)
            : _hiddenOn(site).unhideAll(posts),
      );
    }
    if (!hidden) return;

    _feedback.show(
      (t) => t.post.bulk.hidden(n: posts.length),
      onUndo: () {
        for (final MapEntry(key: site, value: posts) in added.entries) {
          unawaited(_hiddenOn(site).unhideAll(posts));
        }
      },
    );
  }

  HiddenPostsNotifier _hiddenOn(String site) =>
      _ref.read(hiddenPostsProvider(site).notifier);

  Future<({List<MultiSearchPost> saved, Set<String> failedSites})> _onEach(
    List<MultiSearchPost> posts,
    Future<MultiSearchOutcome> Function(MultiSearchPost post) action, {
    required Duration pace,
  }) async {
    final failedSites = <String>{};
    final saved = <MultiSearchPost>[];
    var failures = 0;

    for (final (i, post) in posts.indexed) {
      if (i > 0) await Future<void>.delayed(pace);

      final outcome = await action(post);
      failedSites.addAll(outcome.failed.map((e) => e.name));
      if (outcome.done.isNotEmpty) {
        saved.add(post);
        failures = 0;
      } else if (++failures >= kMaxLikeFailures) {
        break;
      }
    }

    return (saved: saved, failedSites: failedSites);
  }

  void _showFailed(Set<String> sites) => _feedback.show(
    (t) => t.multi_search.failed_on(sites: sites.join(', ')),
  );
}
