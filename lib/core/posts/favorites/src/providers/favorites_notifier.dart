// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../save_everywhere/providers.dart';
import '../../../post/types.dart';
import '../data/providers.dart';
import '../types/types.dart';
import 'liked_posts.dart';
import 'likes_import.dart';

final favoritesProvider =
    NotifierProvider.family<
      FavoritesNotifier,
      IMap<int, bool>,
      BooruConfigAuth
    >(
      FavoritesNotifier.new,
    );

final favoriteProvider = Provider.autoDispose
    .family<bool, (BooruConfigAuth, int)>(
      (ref, params) {
        final (config, postId) = params;
        return ref.watch(favoritesProvider(config))[postId] ?? false;
      },
    );

final favoriteStatusProvider = Provider.autoDispose
    .family<bool?, (BooruConfigAuth, int)>(
      (ref, params) {
        final (config, postId) = params;
        return ref.watch(favoritesProvider(config))[postId];
      },
    );

final favoriteStatusLoaderProvider = FutureProvider.autoDispose
    .family<void, (BooruConfigAuth, int)>((ref, params) async {
      final (config, postId) = params;
      final status = ref.watch(favoriteStatusProvider(params));

      if (status != null) return;

      await ref.read(favoritesProvider(config).notifier).checkFavorites([
        postId,
      ]);
    });

final canFavoriteProvider = Provider.family<bool, BooruConfigAuth>((
  ref,
  config,
) {
  return ref.watch(favoriteRepoProvider(config)).canFavorite();
});

class FavoritesNotifier
    extends FamilyNotifier<IMap<int, bool>, BooruConfigAuth> {
  @override
  IMap<int, bool> build(BooruConfigAuth arg) {
    final account = likesAccountOf(arg);
    if (account == null) return <int, bool>{}.lock;

    var disposed = false;
    ref.onDispose(() => disposed = true);
    unawaited(
      Future.microtask(() async {
        if (!disposed) await _catchUp();
      }),
    );
    return {
      for (final id in ref.read(likedPostsProvider(account)).ids) id: true,
    }.lock;
  }

  /// Keeps the likes of sites that can't be asked about them.
  LikedPostsNotifier? get _memory => switch (likesAccountOf(arg)) {
    final account? => ref.read(likedPostsProvider(account).notifier),
    null => null,
  };

  Future<void> _catchUp() async {
    final site = ref
        .read(booruConfigProvider)
        .firstWhereOrNull((e) => e.auth == arg);
    if (site == null) return;
    await ref.read(likesImportProvider(site.id).notifier).catchUp();
  }

  /// Notes posts that turned out to be liked.
  void remember(Iterable<int> postIds) {
    if (postIds.every((id) => state[id] ?? false)) return;
    state = state.addAll({for (final id in postIds) id: true}.lock);
    _memory?.add(postIds);
  }

  /// Takes over the likes that were read from the site.
  void finishImport(ISet<int> postIds) {
    final memory = _memory;
    if (memory == null) return;

    memory.finishImport(ids: postIds);
    final liked = ref.read(likedPostsProvider(memory.arg)).ids;
    state = {
      for (final id in state.keys) id: false,
      for (final id in liked) id: true,
    }.lock;
  }

  FavoriteRepository get repo => ref.read(favoriteRepoProvider(arg));

  void preload<T extends Post>(List<T> posts) => preloadInternal(
    posts,
    selfFavorited: (post) => repo.isPostFavorited(post),
  );

  Future<void> checkFavorites(List<int> postIds) async {
    // Filter postIds not in cache
    final postIdsToCheck = postIds
        .where((postId) => !state.containsKey(postId))
        .toList();

    if (postIdsToCheck.isEmpty) return;

    final favoritedPosts = await repo.filterFavoritedPosts(postIdsToCheck);

    // Merge into current state; another lookup or user action may have resolved
    // these IDs while the request was pending.
    final cache = state.unlock;
    for (final postId in postIdsToCheck) {
      cache.putIfAbsent(postId, () => favoritedPosts.contains(postId));
    }

    state = cache.lock;
  }

  /// Adds a post the user liked, and saves it on their other sites if that is
  /// turned on.
  Future<AddFavoriteStatus> addPost(Post post) async {
    final status = await add(post.id);
    if (status == AddFavoriteStatus.success) {
      ref.read(saveEverywhereProvider).onSaved(arg, [post]);
    }

    return status;
  }

  Future<AddFavoriteStatus> add(int postId) async {
    if (state[postId] ?? false) return AddFavoriteStatus.alreadyExists;

    state = state.add(postId, true);

    final AddFavoriteStatus status;
    try {
      status = await repo.addToFavorites(postId);
    } catch (_) {
      state = state.add(postId, false);
      rethrow;
    }
    if (status != AddFavoriteStatus.success &&
        status != AddFavoriteStatus.alreadyExists) {
      state = state.add(postId, false);
    } else {
      _memory?.add([postId]);
    }

    return status;
  }

  Future<bool> remove(int postId) async {
    if (state[postId] == false) return true;

    state = state.add(postId, false);

    final bool success;
    try {
      success = await repo.removeFromFavorites(postId);
    } catch (_) {
      state = state.add(postId, true);
      rethrow;
    }
    if (!success) {
      state = state.add(postId, true);
    } else {
      _memory?.remove(postId);
    }

    return success;
  }

  void removeLocalFavorite(int postId) {
    final newData = state.add(postId, false);
    state = newData;
  }

  void preloadInternal<T extends Post>(
    List<T> posts, {
    bool Function(T post)? selfFavorited,
  }) {
    final data = state.unlock;
    final memory = _memory;

    for (final post in posts) {
      final favorited = selfFavorited != null ? selfFavorited(post) : false;
      // Posts of these sites don't say whether they are liked.
      if (!favorited && memory != null && (data[post.id] ?? false)) continue;
      data[post.id] = favorited;
    }

    state = data.lock;
    memory?.add([
      for (final post in posts)
        if (data[post.id] ?? false) post.id,
    ]);
  }
}
