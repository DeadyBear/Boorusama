// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:math';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../bookmarks/providers.dart';
import '../../bookmarks/types.dart';
import '../../boorus/booru/types.dart';
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/hidden/providers.dart';
import '../../tags/local/providers.dart';
import '../../tags/local/types.dart';
import '../../tags/tag/providers.dart';
import '../../tags/tag/types.dart';
import 'followed_artists.dart';

const kDismissedArtistsKey = 'dismissed_artist_suggestions';

/// How many artists are shown at a time.
const _kPageSize = 30;
const _kTagsPerLookup = 100;
const _kSuspiciousTags = 20;

/// Enough for thousands of tags. The answers are kept, so the next time goes on
/// from there.
const _kMaxLookups = 40;
const _kLookupPause = Duration(milliseconds: 700);

/// Older bookmarks say less about what the user likes now.
const _kRecentDays = 180;

class ArtistSuggestion extends Equatable {
  const ArtistSuggestion(this.name, {required this.bookmarks});

  final String name;

  /// How many bookmarked images are by the artist.
  final int bookmarks;

  @override
  List<Object?> get props => [name, bookmarks];
}

typedef ArtistSuggestions = ({
  List<ArtistSuggestion> artists,

  /// Whether it stopped looking, until more are asked for.
  bool done,
  bool hasMore,

  /// Whether some tags couldn't be looked up, so artists may be missing.
  bool incomplete,
});

/// A tag and how much the bookmarks favor it.
typedef RankedTag = ({String name, double score, int count});

/// Tags of the bookmarks, most relevant first. An image that is bookmarked on
/// several sites counts once.
List<RankedTag> rankBookmarkTags(Iterable<Bookmark> bookmarks, DateTime now) {
  final images = <String, ({Set<String> tags, DateTime date})>{};
  for (final bookmark in bookmarks) {
    final key = parseMd5(bookmark.md5) ?? bookmark.originalUrl;
    final known = images[key];
    images[key] = (
      tags: {
        ...?known?.tags,
        for (final tag in bookmark.tags) normalizeArtist(tag),
      },
      date: known != null && known.date.isAfter(bookmark.createdAt)
          ? known.date
          : bookmark.createdAt,
    );
  }

  final scores = <String, double>{};
  final counts = <String, int>{};
  for (final (:tags, :date) in images.values) {
    final age = max(0, now.difference(date).inDays);
    // At least half, so old favorites aren't forgotten.
    final weight = 0.5 + 0.5 * exp(-age / _kRecentDays);
    for (final tag in tags) {
      scores[tag] = (scores[tag] ?? 0) + weight;
      counts[tag] = (counts[tag] ?? 0) + 1;
    }
  }

  return [
    for (final MapEntry(key: name, value: score) in scores.entries)
      // Commas separate tags in lookups.
      if (name.isNotEmpty && !name.contains(','))
        (name: name, score: score, count: counts[name]!),
  ].sorted((a, b) {
    final order = b.score.compareTo(a.score);
    return order != 0 ? order : a.name.compareTo(b.name);
  });
}

/// Suggestions the user doesn't want to see again.
final dismissedArtistsProvider =
    NotifierProvider<DismissedArtistsNotifier, Set<String>>(
      DismissedArtistsNotifier.new,
    );

class DismissedArtistsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final saved = ref.watch(miscDataStoreProvider).get(kDismissedArtistsKey);
    if (saved == null) return const {};

    try {
      return switch (jsonDecode(saved)) {
        final List<dynamic> names => names.whereType<String>().toSet(),
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> add(String artist) {
    state = {...state, artist};
    return ref
        .read(miscDataStoreProvider)
        .put(kDismissedArtistsKey, jsonEncode(state.toList()));
  }
}

final suggestionPagerProvider = Provider.autoDispose<SuggestionPager>((ref) {
  final pager = SuggestionPager();
  ref.onDispose(pager.loadMore);
  return pager;
});

/// Holds the suggestions back until the user wants more.
class SuggestionPager {
  Completer<void>? _waiting;

  Future<void> wait() => (_waiting = Completer()).future;

  void loadMore() {
    _waiting?.complete();
    _waiting = null;
  }
}

/// Artists the user bookmarks most and doesn't follow yet. Grows while tags are
/// looked up, a page at a time.
final artistSuggestionsProvider = StreamProvider.autoDispose<ArtistSuggestions>(
  (ref) async* {
    var cancelled = false;
    ref.onDispose(() => cancelled = true);
    final pager = ref.watch(suggestionPagerProvider);

    final repo = await ref.read(bookmarkRepoProvider.future);
    final bookmarks = await repo.getAllBookmarksOrEmpty(
      imageUrlResolver: (booruId) =>
          ref.read(bookmarkUrlResolverProvider(booruId)),
    );
    if (cancelled) return;

    final skipped = {
      ...ref.read(followedNamesProvider),
      ...ref.read(dismissedArtistsProvider),
      for (final artist in ref.read(hiddenArtistsProvider))
        normalizeArtist(artist),
    };
    final lookup = await ArtistTagLookup.create(ref);
    final batches = rankBookmarkTags(
      bookmarks,
      DateTime.now(),
    ).where((e) => !skipped.contains(e.name)).slices(_kTagsPerLookup).toList();
    final artists = <String, ArtistSuggestion>{};
    var limit = _kPageSize;
    var next = 0;

    ArtistSuggestions page({required bool done, bool hasMore = false}) => (
      artists: artists.values.take(limit).toList(),
      done: done,
      hasMore: hasMore,
      incomplete: done && lookup.hasFailed && artists.length < limit,
    );

    while (true) {
      while (next < batches.length &&
          artists.length < limit &&
          !lookup.exhausted) {
        final tags = batches[next];
        final found = await lookup.artistsAmong([for (final e in tags) e.name]);
        if (cancelled) return;

        for (final (:name, score: _, :count) in tags) {
          if (found.contains(name) && namesArtist(name)) {
            artists.putIfAbsent(
              name,
              () => ArtistSuggestion(name, bookmarks: count),
            );
          }
        }
        // Otherwise some of its tags may not have been looked up.
        if (!lookup.exhausted) next++;
        if (artists.length < limit) yield page(done: false);
      }

      final hasMore =
          artists.length > limit || next < batches.length || lookup.hasFailed;
      yield page(done: true, hasMore: hasMore);
      if (!hasMore) return;

      await pager.wait();
      if (cancelled) return;

      if (artists.length >= limit) limit += _kPageSize;
      // The answers are kept, so only what is missing is asked again.
      if (next >= batches.length && lookup.hasFailed) next = 0;
      lookup.retry();
      yield page(done: false);
    }
  },
);

/// Tells artists, and other kinds of tags, apart. Bookmarks don't say which is which.
class ArtistTagLookup {
  ArtistTagLookup._(this._ref, this._cache, this._sites, this._hosts);

  static Future<ArtistTagLookup> create(Ref ref) async {
    final profiles = ref.read(booruConfigProvider);

    return ArtistTagLookup._(
      ref,
      await ref.read(tagCacheRepositoryProvider.future),
      // These take many tags at once, and know most artists between them.
      [
        for (final type in [BooruType.danbooru, BooruType.gelbooru])
          ?profiles.firstWhereOrNull((e) => e.auth.booruType == type)?.auth,
      ],
      {for (final site in profiles) site.auth.url},
    );
  }

  final Ref _ref;
  final TagCacheRepository _cache;
  final List<BooruConfigAuth> _sites;

  /// Sites whose tags may have been saved before.
  final Set<String> _hosts;

  var _lookups = 0;
  final _down = <String>{};

  /// Whether no more tags can be looked up for now.
  bool get exhausted =>
      _lookups >= _kMaxLookups ||
      (_sites.isNotEmpty && _down.length == _sites.length);

  bool get hasFailed => _down.isNotEmpty;

  /// Asks sites that were down again.
  void retry() {
    _lookups = 0;
    _down.clear();
  }

  Future<Set<String>> artistsAmong(List<String> tags) async => {
    for (final MapEntry(:key, :value) in (await categoriesOf(tags)).entries)
      if (value == 'artist') key,
  };

  /// What each tag stands for, without those nobody knows.
  Future<Map<String, String>> categoriesOf(List<String> tags) async {
    final categories = <String, String>{};
    final unknown = tags.toSet();
    void learn(String tag, String category) {
      final name = normalizeArtist(tag);
      if (!unknown.remove(name)) return;
      categories[name] = category;
    }

    final asked = {for (final site in _sites) site.url};
    for (final host in _hosts) {
      if (unknown.isEmpty) break;
      final known = await _cache.resolveTags(host, unknown.toList());
      for (final tag in known.found) {
        // Saved below when a site was asked and doesn't have the tag.
        if (tag.category != 'unknown' || asked.contains(host)) {
          learn(tag.tagName, tag.category);
        }
      }
    }

    var everyoneAnswered = _sites.isNotEmpty;
    for (final site in _sites) {
      if (unknown.isEmpty) break;
      if (_down.contains(site.url) || _lookups >= _kMaxLookups) {
        everyoneAnswered = false;
        continue;
      }

      final found = await _lookUp(site, {...unknown});
      // Failures look like empty answers too. A site that knows none of many
      // tags isn't working.
      if (found.isEmpty) {
        everyoneAnswered = false;
        if (unknown.length >= _kSuspiciousTags) _down.add(site.url);
        continue;
      }
      await _cache.saveTagsBatch([
        for (final tag in found) TagInfo.fromTag(siteHost: site.url, tag: tag),
      ]);
      for (final tag in found) {
        learn(tag.name, tag.category.name);
      }
    }

    if (everyoneAnswered) {
      await _cache.saveTagsBatch([
        for (final tag in unknown)
          TagInfo(
            siteHost: _sites.last.url,
            tagName: tag,
            category: 'unknown',
          ),
      ]);
    }

    return categories;
  }

  Future<List<Tag>> _lookUp(BooruConfigAuth site, Set<String> tags) async {
    if (_lookups++ > 0) await Future<void>.delayed(_kLookupPause);

    try {
      return await _ref
          .read(tagRepoProvider(site))
          .getTagsByName(tags, 1)
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      _down.add(site.url);
      _ref
          .read(loggerProvider)
          .error('Following', 'Tag lookup failed: ${e.runtimeType}');
      return const [];
    }
  }
}
