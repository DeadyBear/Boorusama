// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../bookmarks/providers.dart';
import '../../bookmarks/types.dart';
import '../../following/providers.dart';
import '../../posts/hidden/providers.dart';

/// How many of each kind are shown at a time.
const _kPageSize = 20;
const _kTagsPerLookup = 100;

/// Sites keep works without a series under this title.
const _kNotTitles = {'original'};

enum StatKind {
  characters('character'),
  titles('copyright'),
  artists('artist');

  const StatKind(this.category);

  final String category;
}

/// A tag and how many bookmarked images have it.
typedef TagStat = ({String tag, int count});

typedef BookmarkStats = ({
  /// The most bookmarked ones first.
  Map<StatKind, List<TagStat>> tags,

  /// Whether it stopped looking, until more are asked for.
  bool done,
  bool hasMore,

  /// Whether some tags couldn't be looked up, so some may be missing.
  bool incomplete,
});

final statsPagerProvider = Provider.autoDispose<SuggestionPager>((ref) {
  final pager = SuggestionPager();
  ref.onDispose(pager.loadMore);
  return pager;
});

/// What the user bookmarks most. Grows while tags are looked up, as bookmarks
/// don't say what a tag stands for.
final bookmarkStatsProvider = StreamProvider.autoDispose<BookmarkStats>((
  ref,
) async* {
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  final pager = ref.watch(statsPagerProvider);

  final repo = await ref.read(bookmarkRepoProvider.future);
  final bookmarks = await repo.getAllBookmarksOrEmpty(
    imageUrlResolver: (booruId) =>
        ref.read(bookmarkUrlResolverProvider(booruId)),
  );
  if (cancelled) return;

  final all = rankBookmarkTags(bookmarks, DateTime.now());
  // Most tags are on a single bookmark, which says nothing about favorites.
  final often = all.where((e) => e.count > 1).toList();
  final batches = (often.isEmpty ? all : often)
      .sorted((a, b) {
        final order = b.count.compareTo(a.count);
        return order != 0 ? order : a.name.compareTo(b.name);
      })
      .slices(_kTagsPerLookup)
      .toList();
  final skipped = {
    ..._kNotTitles,
    for (final artist in ref.read(hiddenArtistsProvider))
      normalizeArtist(artist),
  };
  final lookup = await ArtistTagLookup.create(ref);
  final found = {
    for (final kind in StatKind.values) kind: <String, TagStat>{},
  };
  var limit = _kPageSize;
  var next = 0;

  bool isFull() => found.values.every((e) => e.length >= limit);
  BookmarkStats page({required bool done, bool hasMore = false}) => (
    tags: {
      for (final MapEntry(:key, :value) in found.entries)
        key: value.values.take(limit).toList(),
    },
    done: done,
    hasMore: hasMore,
    incomplete: done && lookup.hasFailed && !isFull(),
  );

  while (true) {
    while (next < batches.length && !isFull() && !lookup.exhausted) {
      final tags = batches[next];
      final categories = await lookup.categoriesOf([
        for (final e in tags) e.name,
      ]);
      if (cancelled) return;

      for (final (:name, score: _, :count) in tags) {
        final kind = StatKind.values.firstWhereOrNull(
          (e) => e.category == categories[name],
        );
        if (kind == null || skipped.contains(name) || !namesArtist(name)) {
          continue;
        }
        found[kind]!.putIfAbsent(name, () => (tag: name, count: count));
      }
      // Otherwise some of its tags may not have been looked up.
      if (!lookup.exhausted) next++;
      if (!isFull()) yield page(done: false);
    }

    final hasMore =
        found.values.any((e) => e.length > limit) ||
        next < batches.length ||
        lookup.hasFailed;
    yield page(done: true, hasMore: hasMore);
    if (!hasMore) return;

    await pager.wait();
    if (cancelled) return;

    if (isFull() || found.values.any((e) => e.length > limit)) {
      limit += _kPageSize;
    }
    // The answers are kept, so only what is missing is asked again.
    if (next >= batches.length && lookup.hasFailed) next = 0;
    lookup.retry();
    yield page(done: false);
  }
});
