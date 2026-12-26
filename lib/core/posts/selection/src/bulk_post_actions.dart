// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../foundation/loggers.dart';
import '../../../bookmarks/providers.dart';
import '../../../bookmarks/types.dart';
import '../../../boorus/engine/providers.dart';
import '../../../configs/config/types.dart';
import '../../../save_everywhere/providers.dart';
import '../../../settings/providers.dart';
import '../../hidden/providers.dart';
import '../../post/types.dart';
import 'bulk_feedback.dart';

/// Sites limit how fast an account can like posts.
const kLikePace = Duration(milliseconds: 1200);

/// Failures in a row after which the rest would most likely fail too.
const kMaxLikeFailures = 3;

final bulkPostActionsProvider = Provider<BulkPostActions>(BulkPostActions.new);

/// Actions on several posts of a site. They can outlive the page they were
/// started from, so messages are shown on the current one.
class BulkPostActions {
  BulkPostActions(this._ref);

  final Ref _ref;

  BulkFeedback get _feedback => _ref.read(bulkFeedbackProvider);

  /// Called after the user bookmarked [posts] of a site, which also likes them
  /// there if that is turned on.
  Future<void> onBookmarked(BooruConfigAuth auth, List<Post> posts) async {
    if (!_ref.read(settingsProvider).favoriteOnBookmark || posts.isEmpty) {
      return;
    }

    final repo = _ref
        .read(booruEngineRegistryProvider)
        .getRepository(auth.booruType);
    // Bookmarks work without an account.
    if (!(await repo?.canAddToFavorites(_ref, auth) ?? false)) return;

    if (posts.length > 1) return like(auth, posts, saveElsewhere: false);

    if (!await _like(auth, posts.single)) {
      _feedback.show((t) => t.favorites.update.failure);
    }
  }

  /// Also saves the posts on other sites, if that is turned on and
  /// [saveElsewhere] is true.
  Future<void> like(
    BooruConfigAuth auth,
    List<Post> posts, {
    bool saveElsewhere = true,
  }) async {
    _feedback.show((t) => t.post.bulk.liking(n: posts.length));

    final liked = <Post>[];
    var failures = 0;
    for (final (i, post) in posts.indexed) {
      if (i > 0) await Future<void>.delayed(kLikePace);

      if (await _like(auth, post)) {
        liked.add(post);
        failures = 0;
      } else if (++failures >= kMaxLikeFailures) {
        break;
      }
    }

    _feedback.show(
      (t) => liked.length == posts.length
          ? t.post.bulk.liked(n: liked.length)
          : t.post.bulk.partly_liked(n: liked.length, total: posts.length),
    );
    if (saveElsewhere) _ref.read(saveEverywhereProvider).onSaved(auth, liked);
  }

  Future<bool> _like(BooruConfigAuth auth, Post post) async {
    try {
      return await _ref
              .read(booruEngineRegistryProvider)
              .getRepository(auth.booruType)
              ?.addToFavorites(_ref, auth, post) ??
          false;
    } catch (e) {
      _ref
          .read(loggerProvider)
          .error('BulkActions', 'Like failed: ${e.runtimeType}');
      return false;
    }
  }

  Future<void> removeBookmarks(BooruConfigAuth auth, List<Post> posts) async {
    final ids = {
      for (final post in posts)
        BookmarkUniqueId.fromPost(post, auth.booruIdHint),
    };
    final repo = await _ref.read(bookmarkRepoProvider.future);
    final all = await repo.getAllBookmarksOrEmpty(
      imageUrlResolver: (booruId) =>
          _ref.read(bookmarkUrlResolverProvider(booruId)),
    );
    final saved = all.where((e) => ids.contains(e.uniqueId)).toList();

    final context = _feedback.context;
    if (context == null || !context.mounted || saved.isEmpty) return;
    await _ref.read(bookmarkProvider.notifier).removeWithUndo(context, saved);
  }

  void setHidden(
    BooruConfigAuth auth,
    List<Post> posts, {
    required bool hidden,
  }) {
    final notifier = _ref.read(
      hiddenPostsProvider(auth.hiddenPostsSite).notifier,
    );
    final ids = {for (final post in posts) post.id};
    if (!hidden) {
      unawaited(notifier.unhideAll(ids));
      return;
    }

    // Posts that were hidden before stay that way after an undo.
    final added = ids.where((id) => !notifier.isHidden(id)).toSet();
    unawaited(notifier.hideAll(ids));
    _feedback.show(
      (t) => t.post.bulk.hidden(n: ids.length),
      onUndo: () => unawaited(notifier.unhideAll(added)),
    );
  }
}
