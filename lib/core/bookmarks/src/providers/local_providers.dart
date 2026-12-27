// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../boorus/anime-pictures/tags/providers.dart';
import '../../../../boorus/e621/tags/providers.dart';
import '../../../../boorus/gelbooru_v2/tags/providers.dart';
import '../../../../boorus/hybooru/tags/providers.dart';
import '../../../../foundation/riverpod/riverpod.dart';
import '../../../boorus/booru/types.dart';
import '../../../cache/providers.dart';
import '../../../configs/config/types.dart';
import '../../../multi_search/types.dart';
import '../../../search/local/types.dart';
import '../../../tags/local/providers.dart';
import '../../../tags/tag/providers.dart';
import '../../../tags/tag/types.dart';
import '../../providers.dart';
import '../data/bookmark_convert.dart';
import '../types/bookmark.dart';
import '../types/bookmark_repository.dart';
import 'bookmark_shuffle_provider.dart';

enum BookmarkSortType {
  newest,
  oldest,
  random,
}

/// Bookmarks of the same image, the oldest first.
typedef BookmarkGroup = List<Bookmark>;

/// Puts bookmarks of the same image together. Those without an MD5 stay alone.
List<BookmarkGroup> groupBookmarks(Iterable<Bookmark> bookmarks) {
  final groups = <Object, BookmarkGroup>{};
  for (final bookmark in bookmarks) {
    final key = parseMd5(bookmark.md5) ?? bookmark.id;
    (groups[key] ??= []).add(bookmark);
  }
  return [
    for (final group in groups.values)
      group.sorted((a, b) => a.createdAt.compareTo(b.createdAt)),
  ];
}

Set<String> tagsOfBookmarks(BookmarkGroup group) => group.length == 1
    ? group.first.tags
    : {for (final bookmark in group) ...bookmark.tags};

List<BookmarkGroup> filterBookmarks({
  required List<Bookmark> bookmarks,
  required bool merge,
  required String query,
  required BookmarkSortType sortType,
  String? selectedBooruUrl,
  BookmarkShuffleState? shuffleState,
}) {
  final matcher = TagMatcher.parse(
    query,
    among: bookmarks.map((e) => e.tags),
  );

  // The site comes first, so only its own bookmarks are shown and removed.
  final ofSite = selectedBooruUrl == null
      ? bookmarks
      : bookmarks.where((e) => e.sourceUrl.contains(selectedBooruUrl));
  final groups = merge
      ? groupBookmarks(ofSite)
      : [
          for (final e in ofSite) [e],
        ];
  // Sites tag the same image differently, so any of its tags will do.
  final filtered = matcher.isEmpty
      ? groups
      : groups.where((e) => matcher.matches(tagsOfBookmarks(e)));

  final sorted = filtered
      .sorted(
        (a, b) => switch (sortType) {
          BookmarkSortType.newest => b.first.createdAt.compareTo(
            a.first.createdAt,
          ),
          BookmarkSortType.oldest => a.first.createdAt.compareTo(
            b.first.createdAt,
          ),
          BookmarkSortType.random => 0, // No initial sorting for random
        },
      )
      .toList();

  if (sortType == BookmarkSortType.random) {
    final activeShuffleState = shuffleState?.seed != null
        ? shuffleState!
        : const BookmarkShuffleState().withNewShuffle();
    return activeShuffleState.applyShuffleToList(
      sorted,
      key: (group) => group.first.id,
    );
  }

  return sorted;
}

const kMergeBookmarksKey = 'merge_bookmarks';

/// Whether an image that is bookmarked on several sites is listed once.
final mergeBookmarksProvider = NotifierProvider<MergeBookmarksNotifier, bool>(
  MergeBookmarksNotifier.new,
);

class MergeBookmarksNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kMergeBookmarksKey) != 'false';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref.read(miscDataStoreProvider).put(kMergeBookmarksKey, '$enabled');
  }
}

final bookmarkEditProvider = StateProvider.autoDispose<bool>((ref) => false);

final tagCountProvider = FutureProvider.autoDispose.family<int, String>((
  ref,
  tag,
) async {
  final tagMap = await ref.watch(tagMapProvider.future);

  return tagMap[tag] ?? 0;
});

final tagMapProvider = FutureProvider.autoDispose<Map<String, int>>((
  ref,
) async {
  ref.cacheFor(const Duration(seconds: 3));
  final bookmarks = await (await ref.watch(bookmarkRepoProvider.future))
      .getAllBookmarksOrEmpty(
        imageUrlResolver: (booruId) =>
            ref.read(bookmarkUrlResolverProvider(booruId)),
      );

  // Counts what the page would show.
  final groups = ref.watch(mergeBookmarksProvider)
      ? groupBookmarks(bookmarks)
      : [
          for (final bookmark in bookmarks) [bookmark],
        ];

  return groups.fold<Map<String, int>>(
    {},
    (map, group) {
      for (final tag in tagsOfBookmarks(group)) {
        map.update(tag, (value) => value + 1, ifAbsent: () => 1);
      }
      return map;
    },
  );
});

final selectedBooruUrlProvider = StateProvider.autoDispose<String?>((ref) {
  return null;
});

final selectedBookmarkSortTypeProvider =
    StateProvider.autoDispose<BookmarkSortType>(
      (ref) => BookmarkSortType.newest,
    );

final availableBooruUrlsProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final bookmarks = await (await ref.watch(bookmarkRepoProvider.future))
      .getAllBookmarksOrEmpty(
        imageUrlResolver: (booruId) =>
            ref.read(bookmarkUrlResolverProvider(booruId)),
      );

  return bookmarks.fold(
    <String>{},
    (hosts, bookmark) {
      final uri = Uri.tryParse(bookmark.sourceUrl);
      if (uri?.host != null) hosts.add(uri!.host);
      return hosts;
    },
  ).toList();
});

final bookmarkTagGroupsProvider = FutureProvider.autoDispose
    .family<List<TagGroupItem>?, (BooruConfigAuth, BookmarkPost)>((
      ref,
      params,
    ) async {
      ref.cacheFor(const Duration(seconds: 30));

      final config = params.$1;
      final post = params.$2;

      final tagExtractor = ref.watch(bookmarkTagExtractorProvider(config));

      final tags = await tagExtractor.extractTags(
        post,
      );

      return createTagGroupItems(tags);
    });

final bookmarkTagResolverProvider =
    Provider.family<TagResolver, BooruConfigAuth>((ref, config) {
      return TagResolver(
        tagCacheBuilder: () => ref.watch(tagCacheRepositoryProvider.future),
        siteHost: config.url,
        cachedTagMapper: const CachedTagMapper(),
        tagRepositoryBuilder: () => ref.read(tagRepoProvider(config)),
      );
    });

final bookmarkTagExtractorProvider =
    Provider.family<TagExtractor, BooruConfigAuth>(
      (ref, config) {
        return TagExtractorBuilder(
          siteHost: config.url,
          tagCache: ref.watch(tagCacheRepositoryProvider.future),
          sorter: TagSorter.defaults(),
          fetcher: (post, options) {
            final tagResolver = ref.read(bookmarkTagResolverProvider(config));

            if (post case final BookmarkPost bookmarkPost) {
              final originalPostId = bookmarkPost.originalPostId;

              if (originalPostId == null) {
                final tags = bookmarkPost.tags;

                return tagResolver.resolveRawTags(tags);
              }

              //FIXME: Need a better way to handle different booru types
              if (config.booruType == BooruType.gelbooruV2) {
                return ref.read(
                  gelbooruV2TagsFromIdProvider((
                    config,
                    originalPostId,
                  )).future,
                );
              } else if (config.booruType == BooruType.hybooru) {
                return ref.read(
                  hybooruTagsFromIdProvider((config, originalPostId)).future,
                );
              } else if (config.booruType == BooruType.zerochan) {
                return ref.read(
                  hybooruTagsFromIdProvider((config, originalPostId)).future,
                );
              } else if (config.booruType == BooruType.animePictures) {
                return ref.read(
                  animePicturesTagsFromIdProvider((
                    config,
                    originalPostId,
                  )).future,
                );
              } else if (config.booruType == BooruType.e621) {
                final resolver = ref.read(e621TagResolverProvider(config));

                return resolver.resolveRawTags(bookmarkPost.tags);
              } else {
                final tags = bookmarkPost.tags;

                return tagResolver.resolveRawTags(tags);
              }
            } else {
              return TagExtractor.extractTagsFromGenericPost(post);
            }
          },
        );
      },
    );
