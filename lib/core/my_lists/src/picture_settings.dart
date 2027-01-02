// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../posts/rating/types.dart';

const kPictureSettingsKey = 'my_lists_pictures';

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
  });

  /// A profile of the user. Null for the site that finds the tags of titles.
  final int? siteId;
  final PictureSort sort;
  final int limit;

  /// Never empty.
  final Set<Rating> ratings;

  PictureSettings copyWith({
    int? Function()? siteId,
    PictureSort? sort,
    int? limit,
    Set<Rating>? ratings,
  }) => PictureSettings(
    siteId: siteId != null ? siteId() : this.siteId,
    sort: sort ?? this.sort,
    limit: limit ?? this.limit,
    ratings: ratings ?? this.ratings,
  );

  String encode() => jsonEncode({
    'siteId': siteId,
    'sort': sort.name,
    'limit': limit,
    'ratings': [
      for (final rating in kPictureRatings)
        if (ratings.contains(rating)) rating.name,
    ],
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
      );
    } on FormatException {
      return defaults;
    }
  }

  @override
  List<Object?> get props => [siteId, sort, limit, ratings];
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
