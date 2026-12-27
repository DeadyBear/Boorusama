// Dart imports:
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
const _kMaxSuggestions = 30;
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
  bool done,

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

/// Artists the user bookmarks most and doesn't follow yet. Grows while tags are
/// looked up.
final artistSuggestionsProvider = StreamProvider.autoDispose<ArtistSuggestions>(
  (ref) async* {
    var cancelled = false;
    ref.onDispose(() => cancelled = true);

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
    final artists = <ArtistSuggestion>[];

    for (final tags in rankBookmarkTags(
      bookmarks,
      DateTime.now(),
    ).where((e) => !skipped.contains(e.name)).slices(_kTagsPerLookup)) {
      if (cancelled) return;

      final found = await lookup.artistsAmong([for (final e in tags) e.name]);
      for (final (:name, score: _, :count) in tags) {
        if (found.contains(name) && namesArtist(name)) {
          artists.add(ArtistSuggestion(name, bookmarks: count));
        }
      }
      // The tags that are left are less relevant than these.
      if (artists.length >= _kMaxSuggestions || lookup.exhausted) break;

      yield (artists: [...artists], done: false, incomplete: false);
    }

    yield (
      artists: artists.take(_kMaxSuggestions).toList(),
      done: true,
      incomplete:
          (lookup.exhausted || lookup.hasFailed) &&
          artists.length < _kMaxSuggestions,
    );
  },
);

/// Tells artists from other tags. Bookmarks don't say which is which.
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

  Future<Set<String>> artistsAmong(List<String> tags) async {
    final artists = <String>{};
    final unknown = tags.toSet();
    void learn(String tag, String category) {
      final name = normalizeArtist(tag);
      if (!unknown.remove(name)) return;
      if (category == 'artist') artists.add(name);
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

    return artists;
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
