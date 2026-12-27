// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../posts/post/types.dart';

const _kFollowedKey = 'followed_artists';

String normalizeArtist(String tag) =>
    tag.trim().toLowerCase().replaceAll(' ', '_');

class FollowedArtist extends Equatable {
  const FollowedArtist(this.name, {this.siteNames = const {}});

  final String name;

  /// What each site calls the artist, for the sites that were asked.
  final Map<String, String> siteNames;

  Set<String> get allNames => {name, ...siteNames.values};

  String nameOn(String site) => siteNames[site] ?? name;

  FollowedArtist withSiteName(String site, String siteName) =>
      FollowedArtist(name, siteNames: {...siteNames, site: siteName});

  Map<String, dynamic> toJson() => {'name': name, 'sites': siteNames};

  static FollowedArtist? fromJson(Object? json) => switch (json) {
    {'name': final String name, 'sites': final Map<dynamic, dynamic> sites}
        when name.isNotEmpty =>
      FollowedArtist(
        name,
        siteNames: {
          for (final MapEntry(:key, :value) in sites.entries)
            if (key is String && value is String) key: value,
        },
      ),
    _ => null,
  };

  @override
  List<Object?> get props => [name, siteNames];
}

/// The artists the user follows, by name.
final followedArtistsProvider =
    NotifierProvider<FollowedArtistsNotifier, List<FollowedArtist>>(
      FollowedArtistsNotifier.new,
    );

class FollowedArtistsNotifier extends Notifier<List<FollowedArtist>> {
  @override
  List<FollowedArtist> build() =>
      _decode(ref.watch(miscDataStoreProvider).get(_kFollowedKey));

  Future<void> follow(Iterable<String> artists) => addAll([
    for (final artist in artists) FollowedArtist(normalizeArtist(artist)),
  ]);

  /// Adds the artists that aren't followed yet.
  Future<void> addAll(Iterable<FollowedArtist> artists) {
    final known = {for (final e in state) ...e.allNames};

    return _save([
      ...state,
      for (final artist in artists)
        if (artist.name.isNotEmpty &&
            !artist.allNames.any(known.contains) &&
            known.add(artist.name))
          artist,
    ]);
  }

  Future<void> unfollow(Iterable<String> artists) {
    final names = {for (final artist in artists) normalizeArtist(artist)};

    return _save([
      for (final e in state)
        if (!e.allNames.any(names.contains)) e,
    ]);
  }

  Future<void> setSiteName(String artist, String site, String siteName) =>
      _save([
        for (final e in state)
          if (e.name == artist) e.withSiteName(site, siteName) else e,
      ]);

  Future<void> _save(List<FollowedArtist> artists) {
    state = artists.sortedBy((e) => e.name);
    return ref
        .read(miscDataStoreProvider)
        .put(_kFollowedKey, jsonEncode(state));
  }

  List<FollowedArtist> _decode(String? value) {
    if (value == null) return const [];

    try {
      return switch (jsonDecode(value)) {
        final List<dynamic> artists => [
          for (final artist in artists) ?FollowedArtist.fromJson(artist),
        ],
        _ => const [],
      };
    } on FormatException {
      return const [];
    }
  }
}

/// Every name of the followed artists.
final followedNamesProvider = Provider<Set<String>>(
  (ref) => {
    for (final artist in ref.watch(followedArtistsProvider)) ...artist.allNames,
  },
);

/// The followed artists among the tags of [post].
Set<String> followedArtistsOf(Post post, Set<String> followed) => {
  for (final tag in {...post.tags, ...?post.artistTags})
    if (normalizeArtist(tag) case final name when followed.contains(name)) name,
};
