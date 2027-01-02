// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../posts/rating/types.dart';

const kPictureSettingsKey = 'my_lists_pictures';

/// Stands for the title or character in a search of the user's own.
const kPictureTag = '{tag}';

/// How many posts to choose a picture from.
const kPictureLimits = [10, 20, 50, 100];

const kPictureRatings = [
  Rating.general,
  Rating.sensitive,
  Rating.questionable,
  Rating.explicit,
];

enum PictureSort {
  score,
  newest,
  random;

  static PictureSort? byName(Object? name) =>
      values.where((e) => e.name == name).firstOrNull;
}

/// Where pictures of titles and characters come from.
class PictureSettings extends Equatable {
  const PictureSettings({
    this.siteId,
    this.sort = PictureSort.score,
    this.limit = 20,
    this.ratings = const {Rating.general},
    this.usesQuery = false,
    this.query = '',
  });

  /// A profile of the user. Null for the site that finds the tags of titles.
  final int? siteId;
  final PictureSort sort;
  final int limit;

  /// Never empty.
  final Set<Rating> ratings;

  /// Whether [query] is used instead of the sorting and the ratings.
  final bool usesQuery;

  /// A search of the user's own, with [kPictureTag] for the title or character.
  final String query;

  /// What to search for to get a picture of [tag].
  String queryFor(String tag) {
    final query = this.query.trim();
    // Without it every picture would be the same.
    return query.contains(kPictureTag)
        ? query.replaceAll(kPictureTag, tag)
        : '$tag $query'.trim();
  }

  /// Null for every rating.
  String? get ratingTag => switch (ratings) {
    final all when all.length == kPictureRatings.length => null,
    final one when one.length == 1 => 'rating:${one.single.toFullString()}',
    final some => 'rating:${some.map((e) => e.toShortString()).join(',')}',
  };

  /// Null for the newest, which come first anyway.
  String? get sortTag => switch (sort) {
    PictureSort.score => 'order:score',
    PictureSort.random => 'order:random',
    PictureSort.newest => null,
  };

  /// A search for the posts that pictures of [tag] are chosen from.
  String searchFor(String tag) =>
      usesQuery ? queryFor(tag) : [tag, ?ratingTag, ?sortTag].join(' ');

  PictureSettings copyWith({
    int? Function()? siteId,
    PictureSort? sort,
    int? limit,
    Set<Rating>? ratings,
    bool? usesQuery,
    String? query,
  }) => PictureSettings(
    siteId: siteId != null ? siteId() : this.siteId,
    sort: sort ?? this.sort,
    limit: limit ?? this.limit,
    ratings: ratings ?? this.ratings,
    usesQuery: usesQuery ?? this.usesQuery,
    query: query ?? this.query,
  );

  String encode() => jsonEncode({
    'siteId': siteId,
    'sort': sort.name,
    'limit': limit,
    'ratings': [
      for (final rating in kPictureRatings)
        if (ratings.contains(rating)) rating.name,
    ],
    // Left out without one, as pictures found earlier are still right.
    if (usesQuery) 'usesQuery': true,
    if (query.isNotEmpty) 'query': query,
  });

  static PictureSettings decode(String? value) {
    const defaults = PictureSettings();
    if (value == null) return defaults;

    try {
      final json = jsonDecode(value);
      if (json is! Map) return defaults;

      final ratings = {
        if (json['ratings'] case final List names)
          for (final rating in kPictureRatings)
            if (names.contains(rating.name)) rating,
      };
      return PictureSettings(
        siteId: switch (json['siteId']) {
          final int id => id,
          _ => null,
        },
        sort: PictureSort.byName(json['sort']) ?? defaults.sort,
        limit: kPictureLimits.contains(json['limit'])
            ? json['limit'] as int
            : defaults.limit,
        ratings: ratings.isEmpty ? defaults.ratings : ratings,
        usesQuery: json['usesQuery'] == true,
        query: switch (json['query']) {
          final String query => query,
          _ => '',
        },
      );
    } on FormatException {
      return defaults;
    }
  }

  @override
  List<Object?> get props => [siteId, sort, limit, ratings, usesQuery, query];
}

final pictureSettingsProvider =
    NotifierProvider<PictureSettingsNotifier, PictureSettings>(
      PictureSettingsNotifier.new,
    );

class PictureSettingsNotifier extends Notifier<PictureSettings> {
  @override
  PictureSettings build() => PictureSettings.decode(
    ref.watch(miscDataStoreProvider).get(kPictureSettingsKey),
  );

  Future<void> save(PictureSettings settings) {
    state = settings;
    return ref
        .read(miscDataStoreProvider)
        .put(kPictureSettingsKey, settings.encode());
  }
}
