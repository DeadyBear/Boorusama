// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../cache/providers.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../multi_search/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/post/providers.dart';
import '../../search/queries/providers.dart';
import '../../search/selected_tags/types.dart';
import '../../search/local/types.dart';
import '../../tags/autocompletes/providers.dart';
import '../../tags/autocompletes/types.dart';
import 'feed_kind.dart';
import 'followed_artists.dart';
import 'following_query.dart';
import 'following_session.dart';

const kFollowingFeedKey = 'following_feed';
const _kLookupPause = Duration(milliseconds: 500);

class FollowingSettings extends Equatable {
  const FollowingSettings({
    this.sites = const {},
    this.seen = const {},
    this.seenFavorites = const {},
  });

  /// The user's choices by profile ID. The others have a default.
  final Map<String, bool> sites;

  /// The newest post of each site when the feed was last opened.
  final Map<String, int> seen;

  /// The same for the feed of favorites.
  final Map<String, int> seenFavorites;

  Map<String, int> seenIn(FeedKind kind) => switch (kind) {
    FeedKind.artists => seen,
    FeedKind.favorites => seenFavorites,
  };

  @override
  List<Object?> get props => [sites, seen, seenFavorites];
}

final followingSettingsProvider =
    NotifierProvider<FollowingSettingsNotifier, FollowingSettings>(
      FollowingSettingsNotifier.new,
    );

class FollowingSettingsNotifier extends Notifier<FollowingSettings> {
  @override
  FollowingSettings build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kFollowingFeedKey));

  Future<void> setSite(BooruConfig site, {required bool enabled}) => _save(
    FollowingSettings(
      sites: {...state.sites, '${site.id}': enabled},
      seen: state.seen,
      seenFavorites: state.seenFavorites,
    ),
  );

  Future<void> markSeen(FeedKind kind, Map<String, int> newest) => _save(
    FollowingSettings(
      sites: state.sites,
      seen: {...state.seen, if (kind == FeedKind.artists) ...newest},
      seenFavorites: {
        ...state.seenFavorites,
        if (kind == FeedKind.favorites) ...newest,
      },
    ),
  );

  Future<void> _save(FollowingSettings settings) {
    state = settings;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kFollowingFeedKey,
          jsonEncode({
            'sites': settings.sites,
            'seen': settings.seen,
            'seenFavorites': settings.seenFavorites,
          }),
        );
  }

  FollowingSettings _decode(String? value) {
    if (value == null) return const FollowingSettings();

    try {
      return switch (jsonDecode(value)) {
        {
              'sites': final Map<String, dynamic> sites,
              'seen': final Map<String, dynamic> seen,
            } &&
            final Map<String, dynamic> json =>
          FollowingSettings(
            sites: {
              for (final MapEntry(:key, :value) in sites.entries)
                if (value is bool) key: value,
            },
            seen: _decodeSeen(seen),
            seenFavorites: _decodeSeen(json['seenFavorites']),
          ),
        _ => const FollowingSettings(),
      };
    } on FormatException {
      return const FollowingSettings();
    }
  }
}

Map<String, int> _decodeSeen(Object? json) => {
  if (json is Map<String, dynamic>)
    for (final MapEntry(:key, :value) in json.entries)
      if (value is int) key: value,
};

/// Sites the feed is made of. By default those that find many artists with one
/// search. Gelbooru also has what is posted on Danbooru.
final followingSitesProvider = Provider<List<BooruConfig>>((ref) {
  final choices = ref.watch(
    followingSettingsProvider.select((settings) => settings.sites),
  );
  final profiles = ref.watch(booruConfigProvider);

  bool isFast(BooruConfig site) =>
      switch (SearchDialect.of(site.auth.booruType)) {
        SearchDialect.gelbooru || SearchDialect.gelbooruV2 => true,
        _ => false,
      };
  // One profile per site is enough.
  final defaults = {
    for (final site in profiles.toList().reversed)
      if (isFast(site)) site.tagNamesKey: site.id,
  }.values.toSet();
  final fallback = defaults.isEmpty ? profiles.firstOrNull?.id : null;

  return [
    for (final site in profiles)
      if (choices['${site.id}'] ??
          (defaults.contains(site.id) || site.id == fallback))
        site,
  ];
});

final artistNameResolverProvider = Provider<ArtistNameResolver>(
  ArtistNameResolver.new,
);

/// Finds out what the sites call the followed artists. Searches for several
/// artists don't follow aliases everywhere.
class ArtistNameResolver {
  ArtistNameResolver(this._ref);

  final Ref _ref;
  var _running = false;

  /// Asks for up to [limit] names that aren't known yet.
  Future<void> resolve({int limit = 20}) async {
    if (_running) return;
    _running = true;

    try {
      final missing = [
        for (final artist in _ref.read(followedArtistsProvider))
          for (final site in _ref.read(followingSitesProvider))
            if (!artist.siteNames.containsKey(site.tagNamesKey))
              (artist: artist.name, site: site),
      ];
      for (final (:artist, :site) in missing.take(limit)) {
        final name = await _find(artist, site);
        if (name != null) {
          await _ref
              .read(followedArtistsProvider.notifier)
              .setSiteName(artist, site.tagNamesKey, name);
        }
        await Future<void>.delayed(_kLookupPause);
      }
    } finally {
      _running = false;
    }
  }

  /// Null if the site can't be asked right now.
  Future<String?> _find(String artist, BooruConfig site) async {
    try {
      final tags = await _ref
          .read(autocompleteRepoProvider(site.auth))
          .getAutocomplete(AutocompleteQuery.text(artist))
          .timeout(const Duration(seconds: 15));

      final exact = tags.any((e) => normalizeArtist(e.value) == artist);
      if (exact) return artist;

      return switch (tags.firstWhereOrNull(
        (e) => normalizeArtist(e.antecedent ?? '') == artist,
      )) {
        final tag? => normalizeArtist(tag.value),
        null => artist,
      };
    } catch (e) {
      _ref
          .read(loggerProvider)
          .error('Following', 'Name lookup failed: ${e.runtimeType}');
      return null;
    }
  }
}

/// Starts a feed of [artists].
FollowingSession createFollowingSession(
  WidgetRef ref,
  List<FollowedArtist> artists, {
  required bool isWholeFeed,
  FeedKind kind = FeedKind.artists,
  TagMatcher? matcher,
}) {
  final settings = ref.read(followingSettingsProvider);
  final settingsNotifier = ref.read(followingSettingsProvider.notifier);
  final tagNames = ref.read(translationSettingsProvider).tagNames;

  /// The user's own names come first.
  String nameOn(FollowedArtist artist, BooruConfig site) {
    final key = site.tagNamesKey;
    final own = tagNames
        .where((names) => names.containsKey(key))
        .firstWhereOrNull((names) => artist.allNames.any(names.containsValue));

    return own?[key] ?? artist.nameOn(key);
  }

  return FollowingSession(
    matcher: matcher,
    sources: [
      for (final site in ref.read(followingSitesProvider))
        (
          site: site,
          groups: {for (final artist in artists) nameOn(artist, site)}
              .slices(
                artistsPerSearch(
                  SearchDialect.of(site.auth.booruType),
                  loggedIn: ref
                      .read(booruLoginDetailsProvider(site.auth))
                      .hasLogin(),
                ),
              )
              .toList(),
        ),
    ],
    actionSites: ref.read(multiSearchSitesProvider),
    seen: settings.seenIn(kind),
    onSeen: isWholeFeed
        ? (newest) => settingsNotifier.markSeen(kind, newest)
        : null,
    fetcher: (site, artists, page) => ref
        .read(postRepoProvider(site.search))
        .getPostsFromController(_tagsFor(ref, site, artists), page),
  );
}

SearchTagSet _tagsFor(WidgetRef ref, BooruConfig site, List<String> artists) {
  final language = ref.read(queryLanguageProvider(site.auth));
  final dialect = SearchDialect.of(site.auth.booruType);

  return dialect == null || artists.length == 1
      ? multiSearchTags(artists.join(' '), language)
      : (SearchTagSet(language: language)
          ..addTexts(anyArtistTags(dialect, artists)));
}
