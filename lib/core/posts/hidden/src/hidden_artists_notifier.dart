// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../blacklists/providers.dart';
import '../../../cache/providers.dart';
import '../../../configs/config/types.dart';
import '../../../tags/tag/providers.dart';
import '../../post/types.dart';

const _kKey = 'hidden_artists';

/// Tags in the artist category that don't name an artist.
const _kNotArtists = {
  'banned_artist',
  'artist_request',
  'voice_actor',
  'conditional_dnp',
  'sound_warning',
  'unknown_artist',
};

/// Whether an artist tag stands for a person.
bool namesArtist(String tag) => !_kNotArtists.contains(_normalize(tag));

String _normalize(String tag) => tag.toLowerCase().replaceAll(' ', '_');

/// Artists hidden with the hide button and still in the global blacklist.
///
/// The blacklist does the hiding, so it works on every site and can be edited
/// there too.
final hiddenArtistsProvider = Provider<ISet<String>>((ref) {
  final blacklist = ref.watch(
    globalBlacklistedTagsProvider.select(
      (value) => value.valueOrNull?.map((e) => e.name).toISet(),
    ),
  );

  return ref
      .watch(hiddenArtistNamesProvider)
      .where((e) => blacklist?.contains(e) ?? false)
      .toISet();
});

/// Every artist hidden with the button, to tell them from other blacklisted
/// tags. Many sites don't say which tags are artists.
final hiddenArtistNamesProvider =
    NotifierProvider<HiddenArtistNamesNotifier, ISet<String>>(
      HiddenArtistNamesNotifier.new,
    );

class HiddenArtistNamesNotifier extends Notifier<ISet<String>> {
  @override
  ISet<String> build() => _decode(ref.watch(miscDataStoreProvider).get(_kKey));

  /// Whether every artist is hidden now.
  Future<bool> hide(Set<String> artists) async {
    await _save(state.addAll(artists));

    var success = true;
    for (final artist in artists) {
      await ref
          .read(globalBlacklistedTagsProvider.notifier)
          .addTag(artist, onError: () => success = false);
    }

    return success;
  }

  Future<void> unhide(Set<String> artists) async {
    final blacklist = await ref.read(globalBlacklistedTagsProvider.future);
    for (final tag in blacklist.where((e) => artists.contains(e.name))) {
      await ref.read(globalBlacklistedTagsProvider.notifier).removeTag(tag);
    }
    await _save(state.removeAll(artists));
  }

  Future<void> _save(ISet<String> artists) {
    state = artists;
    return ref
        .read(miscDataStoreProvider)
        .put(_kKey, jsonEncode(artists.toList()));
  }

  ISet<String> _decode(String? value) {
    if (value == null) return const ISet.empty();

    try {
      return switch (jsonDecode(value)) {
        final List<dynamic> names => names.whereType<String>().toISet(),
        _ => const ISet.empty(),
      };
    } on FormatException {
      return const ISet.empty();
    }
  }
}

extension HiddenArtistsX on ISet<String> {
  /// The post's hidden artists.
  Set<String> of(Post post) => {
    for (final tag in {...post.tags, ...?post.artistTags})
      if (contains(tag)) tag,
  };
}

/// Finds a post's artists. Asks the site if the post doesn't name them.
final artistFinderProvider = Provider<ArtistFinder>(ArtistFinder.new);

class ArtistFinder {
  const ArtistFinder(this._ref);

  final Ref _ref;

  Future<Set<String>> find(Post post, BooruConfigAuth auth) async {
    final known = _clean(post.artistTags ?? const {}, post);
    if (known.isNotEmpty) return known;

    final extractor = _ref.read(tagExtractorProvider(auth));
    if (extractor == null) return const {};

    final result = await Future.sync(
      () => extractor.extractArtistCharacterTags(post),
    ).timeout(const Duration(seconds: 20));

    return _clean(result.artistTags, post);
  }

  /// Uses the post's own spelling, which is what the blacklist compares with.
  Set<String> _clean(Set<String> artists, Post post) {
    final spelling = {for (final tag in post.tags) _normalize(tag): tag};

    return {
      for (final artist in artists)
        if (artist.isNotEmpty && namesArtist(artist))
          spelling[_normalize(artist)] ?? artist,
    };
  }
}
