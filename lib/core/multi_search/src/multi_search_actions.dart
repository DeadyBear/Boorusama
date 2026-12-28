// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../bookmarks/providers.dart';
import '../../bookmarks/types.dart';
import '../../boorus/engine/providers.dart';
import '../../boorus/engine/types.dart';
import '../../configs/config/types.dart';
import '../../downloads/downloader/providers.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/types.dart';
import '../../posts/selection/providers.dart';
import '../../save_everywhere/providers.dart';
import '../../search/queries/providers.dart';
import '../../settings/providers.dart';
import 'best_copy.dart';
import 'multi_search_post.dart';
import 'multi_search_query.dart';

/// Sites an action worked on, and the ones it failed on.
typedef MultiSearchOutcome = ({
  List<BooruConfig> done,
  List<BooruConfig> failed,
});

/// Whether one site's copy is a favorite, or null if that isn't known.
final copyFavoriteStatusProvider = Provider.autoDispose
    .family<bool?, (BooruConfigAuth, Post)>((ref, params) {
      final (auth, post) = params;

      return ref
          .watch(booruEngineRegistryProvider)
          .getRepository(auth.booruType)
          ?.favoriteStatus(ref, auth, post);
    });

final multiSearchActionsProvider = Provider<MultiSearchActions>(
  MultiSearchActions.new,
);

/// Applies likes, bookmarks, hiding and downloads to every copy of an image.
class MultiSearchActions {
  MultiSearchActions(this._ref);

  final Ref _ref;
  final _lookups = <(int, String), Future<Post?>>{};

  Future<MultiSearchOutcome> favorite(MultiSearchPost post) async {
    final sites = await _favoritableSites(post);

    return _onEachCopy(
      post,
      sites: sites,
      findMissing: true,
      (repo, copy) => repo.addToFavorites(_ref, copy.site.auth, copy.post),
    );
  }

  Future<MultiSearchOutcome> unfavorite(MultiSearchPost post) async {
    final sites = await _favoritableSites(post);

    return _onEachCopy(
      post,
      sites: sites,
      (repo, copy) => repo.removeFromFavorites(_ref, copy.site.auth, copy.post),
    );
  }

  Future<MultiSearchOutcome> bookmark(MultiSearchPost post) => _onEachCopy(
    post,
    sites: post.copies.sites,
    findMissing: true,
    parallel: false,
    (_, copy) async {
      var success = true;
      await _ref.read(bookmarkProvider.notifier).addBookmarks(
        copy.site.auth,
        [copy.post],
        onError: () => success = false,
      );
      return success;
    },
  );

  /// The saved bookmarks of every copy.
  Future<List<Bookmark>> bookmarksOf(List<MultiSearchPost> posts) async {
    final ids = {
      for (final post in posts)
        for (final copy in post.copies.all)
          BookmarkUniqueId.fromPost(copy.post, copy.site.auth.booruIdHint),
    };
    final repo = await _ref.read(bookmarkRepoProvider.future);
    final all = await repo.getAllBookmarksOrEmpty(
      imageUrlResolver: (booruId) =>
          _ref.read(bookmarkUrlResolverProvider(booruId)),
    );

    return all.where((e) => ids.contains(e.uniqueId)).toList();
  }

  Future<void> setHidden(MultiSearchPost post, {required bool hidden}) async {
    for (final copy in post.copies.all) {
      final notifier = _ref.read(
        hiddenPostsProvider(copy.site.auth.hiddenPostsSite).notifier,
      );
      await (hidden
          ? notifier.hide(copy.post.id)
          : notifier.unhide(copy.post.id));
    }
  }

  bool isHidden(MultiSearchPost post) => post.copies.all.any(
    (copy) => _ref
        .read(hiddenPostsProvider(copy.site.auth.hiddenPostsSite))
        .contains(copy.post.id),
  );

  /// Downloads the best copy, then saves the image with [saveDownloaded].
  ///
  /// Returns null if the download didn't start.
  Future<MultiSearchOutcome?> download(MultiSearchPost post) async {
    final finder = _ref.read(bestCopyFinderProvider);
    final feedback = _ref.read(bulkFeedbackProvider);
    if (finder.canSearch(post)) {
      feedback.show((t) => t.multi_search.bigger_copies.searching);
    }
    final copy = await finder.find(post);
    if (!post.copies.all.contains(copy)) {
      feedback.show(
        (t) => t.multi_search.bigger_copies.found(
          site: copy.site.name,
          width: copy.post.width.round(),
          height: copy.post.height.round(),
        ),
      );
    }
    final params = _ref.read(
      downloadNotifierParamsProvider((copy.site.auth, copy.site.download)),
    );
    final info = await _ref
        .read(downloadNotifierProvider(params).notifier)
        .download(copy.post, savePost: false);
    if (info == null) return null;

    final outcome = await saveDownloaded(post);
    saveDownloadedElsewhere([post]);
    return outcome;
  }

  /// Bookmarks and likes the image everywhere, as far as that's turned on for
  /// downloads.
  Future<MultiSearchOutcome> saveDownloaded(MultiSearchPost post) => save(
    post,
    bookmarks: _ref.read(bookmarkOnDownloadProvider),
    likes: _ref.read(likeOnDownloadProvider),
  );

  /// Saves images that were just saved on the searched sites on the user's other
  /// sites too, if that is turned on. Goes on in the background.
  void saveElsewhere(
    List<MultiSearchPost> posts, {
    bool likes = true,
    bool bookmarks = true,
  }) {
    if (posts.isEmpty) return;

    _ref
        .read(saveEverywhereProvider)
        .onSavedOnSites(
          posts.first.copies.sites,
          [
            for (final post in posts)
              (auth: post.primary.site.auth, post: post.primary.post),
          ],
          likes: likes,
          bookmarks: bookmarks,
        );
  }

  /// [saveElsewhere] for downloads, which have switches of their own.
  void saveDownloadedElsewhere(List<MultiSearchPost> posts) {
    final bookmarks = _ref.read(bookmarkOnDownloadProvider);
    final likes = _ref.read(likeOnDownloadProvider);
    if (!bookmarks && !likes) return;

    saveElsewhere(posts, likes: likes, bookmarks: bookmarks);
  }

  /// Bookmarks the image, and likes it too if the user turned that on.
  Future<MultiSearchOutcome> saveBookmark(MultiSearchPost post) =>
      likesOnBookmark ? save(post) : bookmark(post);

  bool get likesOnBookmark => _ref.read(settingsProvider).favoriteOnBookmark;

  /// Bookmarks and likes the image everywhere.
  Future<MultiSearchOutcome> save(
    MultiSearchPost post, {
    bool bookmarks = true,
    bool likes = true,
  }) async {
    const nothing = (done: <BooruConfig>[], failed: <BooruConfig>[]);
    final bookmarked = bookmarks ? await bookmark(post) : nothing;
    final favorited = likes ? await favorite(post) : nothing;

    return (
      done: {...bookmarked.done, ...favorited.done}.toList(),
      failed: {...bookmarked.failed, ...favorited.failed}.toList(),
    );
  }

  Future<List<BooruConfig>> _favoritableSites(MultiSearchPost post) async => [
    for (final site in post.copies.sites)
      if (await _repoOf(site)?.canAddToFavorites(_ref, site.auth) ?? false)
        site,
  ];

  BooruRepository? _repoOf(BooruConfig site) =>
      _ref.read(booruEngineRegistryProvider).getRepository(site.auth.booruType);

  Future<MultiSearchOutcome> _onEachCopy(
    MultiSearchPost post,
    Future<bool?> Function(BooruRepository repo, PostCopy copy) action, {
    required List<BooruConfig> sites,
    bool findMissing = false,
    bool parallel = true,
  }) async {
    final siteIds = {for (final site in sites) site.id};
    final done = <BooruConfig>{};
    final failed = <BooruConfig>{};

    Future<void> run(PostCopy copy) async {
      final repo = _repoOf(copy.site);
      if (repo == null) return;

      bool? success;
      try {
        success = await action(repo, copy);
      } catch (e) {
        _logError('Action failed on ${copy.site.name}', e);
        success = false;
      }
      if (success == null) return;
      (success ? done : failed).add(copy.site);
    }

    Future<void> runAll(Iterable<PostCopy> copies) async {
      if (parallel) {
        await Future.wait(copies.map(run));
      } else {
        for (final copy in copies) {
          await run(copy);
        }
      }
    }

    // Known copies first, so the buttons react right away.
    final known = post.copies.all;
    await runAll(known.where((copy) => siteIds.contains(copy.site.id)));

    if (findMissing) {
      final found = await Future.wait([
        for (final site in post.copies.sitesWithoutCopy.toList())
          if (siteIds.contains(site.id)) _findCopy(post, site),
      ]);
      final copies = found.nonNulls.toList();
      copies.forEach(post.copies.add);
      await runAll(copies);
    }

    return (done: done.toList(), failed: failed.toList());
  }

  /// Looks for the image on the searched sites without a known copy.
  Future<void> findCopies(MultiSearchPost post) async {
    final found = await Future.wait([
      for (final site in post.copies.sitesWithoutCopy.toList())
        _findCopy(post, site),
    ]);
    found.nonNulls.forEach(post.copies.add);
  }

  /// Looks the image up by MD5 on a site whose results didn't include it.
  Future<PostCopy?> _findCopy(MultiSearchPost post, BooruConfig site) async {
    final md5 = md5KeyOf(post);
    if (md5 == null) return null;

    final match = await findByMd5(site, md5);

    return match != null ? (site: site, post: match) : null;
  }

  Future<Post?> findByMd5(BooruConfig site, String md5) async {
    final key = (site.id, md5);
    final lookup = _lookups[key] ??= _lookUp(site, md5);
    try {
      return await lookup;
    } catch (e) {
      // The site may be down or not support MD5 searches. Try again next time.
      _lookups.remove(key)?.ignore();
      _logError('MD5 lookup failed on ${site.name}', e);
      return null;
    }
  }

  Future<Post?> _lookUp(BooruConfig site, String md5) async {
    final language = _ref.read(queryLanguageProvider(site.auth));
    final result = await _ref
        .read(postRepoProvider(site.search))
        .getPostsFromController(multiSearchTags('md5:$md5', language), 1)
        .run()
        .timeout(const Duration(seconds: 15));

    return result.fold(
      (error) => throw error,
      // Sites without this search may answer with unrelated posts.
      (data) => data.posts.firstWhereOrNull((e) => md5KeyOf(e) == md5),
    );
  }

  void _logError(String message, Object error) => _ref
      .read(loggerProvider)
      .error('MultiSearch', '$message: ${error.runtimeType}');
}
