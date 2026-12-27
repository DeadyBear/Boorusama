// Package imports:
import 'package:equatable/equatable.dart';

// Project imports:
import '../../boorus/booru/types.dart';
import '../../posts/post/types.dart';
import '../../posts/rating/types.dart';

/// Names of the same tag, by the site that uses them.
typedef TagNames = Map<String, String>;

/// What a site is asked for, and what it can't be asked for.
class TranslatedQuery extends Equatable {
  const TranslatedQuery(
    this.tags, {
    this.skipped = const [],
    this.ratings,
    this.limits = const [],
  });

  final List<String> tags;

  /// Filters the site doesn't have.
  final List<String> skipped;

  /// Ratings to keep when the site can't filter by all of them at once.
  final Set<Rating>? ratings;

  /// Upper ends of ranges, for sites that only take one end.
  final List<MaxValue> limits;

  bool accepts(Post post) =>
      (ratings?.contains(post.rating) ?? true) &&
      limits.every((limit) => limit.accepts(post));

  @override
  List<Object?> get props => [tags, skipped, ratings, limits];
}

class MaxValue extends Equatable {
  const MaxValue(this.metatag, this.max, {this.exclusive = false});

  static const _metatags = {'score', 'width', 'height', 'id'};

  final String metatag;
  final num max;
  final bool exclusive;

  bool accepts(Post post) {
    final value = switch (metatag) {
      'score' => post.score,
      'width' => post.width,
      'height' => post.height,
      _ => post.id,
    };

    return exclusive ? value < max : value <= max;
  }

  @override
  List<Object?> get props => [metatag, max, exclusive];
}

/// How a kind of site writes its filters.
enum SearchDialect {
  /// https://danbooru.donmai.us/wiki_pages/help:cheatsheet
  danbooru(
    sortMetatag: 'order',
    sorts: {
      'id': 'id',
      'score': 'score',
      'updated': 'change',
      'favcount': 'favcount',
      'mpixels': 'mpixels',
      'filesize': 'filesize',
      'random': 'random',
    },
    hasRanges: true,
  ),

  /// https://gelbooru.com/index.php?page=wiki&s=view&id=26263
  gelbooru(
    sortMetatag: 'sort',
    sorts: {
      'id': 'id',
      'score': 'score',
      'rating': 'rating',
      'user': 'user',
      'height': 'height',
      'width': 'width',
      'source': 'source',
      'updated': 'updated',
      'random': 'random',
    },
    otherMetatags: {'source'},
  ),

  /// https://rule34.xxx/index.php?page=help&topic=cheatsheet
  gelbooruV2(
    sortMetatag: 'sort',
    sorts: {
      'id': 'id',
      'score': 'score',
      'user': 'user',
      'height': 'height',
      'width': 'width',
      'parent': 'parent',
      'source': 'source',
      'updated': 'updated',
      'random': 'random',
    },
    otherMetatags: {
      'id',
      'source',
      'sourcedomains',
      'aspectratio',
      'aspectratiof',
    },
    hasSensitiveRating: false,
  ),

  /// https://chan.sankakucomplex.com/wiki/help:_quick_guide and
  /// https://legacy.sankakucomplex.com/wiki/help:cheatsheet
  sankaku(
    sortMetatag: 'order',
    sorts: {
      'id': 'id',
      'score': 'score',
      'mpixels': 'mpixels',
      'random': 'random',
    },
    otherMetatags: {'threshold'},
    hasSensitiveRating: false,
    hasNumberedPosts: false,
  ),

  /// Moebooru and e621, as far as they agree.
  other(
    sortMetatag: 'order',
    sorts: {
      'id': 'id',
      'score': 'score',
      'mpixels': 'mpixels',
      'random': 'random',
    },
    hasRanges: true,
    hasSensitiveRating: false,
  );

  const SearchDialect({
    required this.sortMetatag,
    required this.sorts,
    this.otherMetatags = const {},
    this.hasRanges = false,
    this.hasSensitiveRating = true,
    this.hasNumberedPosts = true,
  });

  final String sortMetatag;

  /// The site's name for each way to sort.
  final Map<String, String> sorts;

  /// Metatags missing from the site's catalog.
  final Set<String> otherMetatags;

  /// Whether `10..20` works.
  final bool hasRanges;

  /// Whether there is more than safe, questionable and explicit.
  final bool hasSensitiveRating;

  /// Whether posts have the ID the site searches by.
  final bool hasNumberedPosts;

  /// Null for sites whose searches are better left alone.
  static SearchDialect? of(BooruType type) => switch (type) {
    BooruType.danbooru => danbooru,
    BooruType.gelbooru => gelbooru,
    BooruType.gelbooruV2 => gelbooruV2,
    BooruType.sankaku => sankaku,
    BooruType.moebooru || BooruType.e621 => other,
    _ => null,
  };
}

/// Writes a search the way one site understands it. Searches can use the words
/// of any site.
class QueryTranslator {
  const QueryTranslator({
    required this.dialect,
    required this.site,
    this.knownMetatags = const {},
    this.siteMetatags,
    this.tagNames = const [],
  });

  final SearchDialect? dialect;

  /// Key of the site in [tagNames].
  final String site;

  /// Metatags of any site, to tell them from tags with a colon.
  final Set<String> knownMetatags;

  /// Metatags of this site, or null if they aren't known.
  final Set<String>? siteMetatags;

  final List<TagNames> tagNames;

  TranslatedQuery translate(List<String> query) {
    final dialect = this.dialect;
    if (dialect == null) {
      return TranslatedQuery([for (final tag in query) _nameOf(tag)]);
    }

    final tags = <String>[];
    final skipped = <String>[];
    final limits = <MaxValue>[];
    final ratings = [
      for (final tag in query)
        if (_RatingFilter.parse(tag) case final filter?) filter,
    ];
    final rating = _translateRatings(ratings, dialect);
    var hasRating = false;

    for (final tag in query) {
      if (rating != null && _RatingFilter.parse(tag) != null) {
        if (!hasRating) tags.addAll(rating.tags);
        hasRating = true;
      } else if (_Sort.parse(tag) case final sort?) {
        final translated = sort.metatag == dialect.sortMetatag
            ? tag
            : sort.writeFor(dialect);
        (translated != null ? tags : skipped).add(translated ?? tag);
      } else if (_isMissing(tag, dialect)) {
        skipped.add(tag);
      } else if (!dialect.hasRanges &&
          (dialect.hasNumberedPosts || !tag.startsWith('id:')) &&
          _Range.parse(tag) != null) {
        final range = _Range.parse(tag)!;
        tags.add(range.lowerEnd);
        if (range.max case final max?) limits.add(max);
      } else {
        tags.add(_nameOf(tag));
      }
    }

    return TranslatedQuery(
      tags,
      skipped: skipped,
      ratings: rating?.keep,
      limits: limits,
    );
  }

  bool _isMissing(String tag, SearchDialect dialect) {
    final name = _metatagOf(tag);
    if (name == null || siteMetatags == null) return false;

    return !siteMetatags!.contains(name) &&
        !dialect.otherMetatags.contains(name) &&
        name != dialect.sortMetatag;
  }

  String? _metatagOf(String tag) {
    final name = RegExp(
      '^[-~]?([a-z0-9_-]+):.',
    ).firstMatch(tag.toLowerCase())?.group(1);

    return knownMetatags.contains(name) ? name : null;
  }

  String _nameOf(String tag) {
    final operator = tag.startsWith('-') || tag.startsWith('~') ? tag[0] : '';
    final name = tag.substring(operator.length).toLowerCase();

    for (final names in tagNames) {
      if (names[site] case final here? when names.containsValue(name)) {
        return '$operator$here';
      }
    }

    return tag;
  }
}

/// Null leaves the tags as they are.
({List<String> tags, Set<Rating>? keep})? _translateRatings(
  List<_RatingFilter> filters,
  SearchDialect dialect,
) {
  if (filters.isEmpty) return null;
  if (dialect == SearchDialect.danbooru &&
      filters.length == 1 &&
      filters.single.worksOnDanbooru) {
    return null;
  }

  const all = {
    Rating.general,
    Rating.sensitive,
    Rating.questionable,
    Rating.explicit,
  };
  final included = filters.where((e) => !e.negated);
  final wanted = included.fold(all, (a, b) => a.intersection(b.ratings));
  final unwanted = {
    for (final filter in filters)
      if (filter.negated) ...filter.ratings,
  };
  final left = wanted.difference(unwanted);
  if (left.isEmpty) return null;

  if (!dialect.hasSensitiveRating) {
    // Safe covers two ratings. Asking for either finds it, and leaving out
    // either hides it.
    final safe = included.isEmpty
        ? left.contains(Rating.general) && left.contains(Rating.sensitive)
        : left.contains(Rating.general) || left.contains(Rating.sensitive);
    final kept = [
      if (safe) 'safe',
      if (left.contains(Rating.questionable)) 'questionable',
      if (left.contains(Rating.explicit)) 'explicit',
    ];

    return (
      tags: switch (kept) {
        [final only] => ['rating:$only'],
        [_, _] => [
          for (final name in const ['safe', 'questionable', 'explicit'])
            if (!kept.contains(name)) '-rating:$name',
        ],
        _ => const [],
      },
      keep: null,
    );
  }

  if (dialect == SearchDialect.danbooru) {
    return (
      tags: [
        if (left.length < all.length)
          'rating:${left.map((e) => e.toShortString()).join(',')}',
      ],
      keep: null,
    );
  }

  // A filter only works once per search there, and takes one rating.
  final others = all.difference(left);
  return switch (left.length) {
    4 => (tags: const [], keep: null),
    1 => (tags: ['rating:${left.single.toFullString()}'], keep: null),
    _ => (
      tags: ['-rating:${others.last.toFullString()}'],
      keep: others.length > 1 ? left : null,
    ),
  };
}

class _RatingFilter {
  const _RatingFilter(
    this.ratings, {
    required this.negated,
    required this.worksOnDanbooru,
  });

  static const _safe = {Rating.general, Rating.sensitive};

  static _RatingFilter? parse(String tag) {
    final match = RegExp(
      r'^(-?)(rating|is):(.+)$',
    ).firstMatch(tag.toLowerCase());
    if (match == null) return null;

    final ratings = <Rating>{};
    var native = true;
    for (final value in match.group(3)!.split(',')) {
      switch ((match.group(2), value)) {
        case ('is', 'sfw'):
          ratings.addAll(_safe);
        case ('is', 'nsfw'):
          ratings.addAll({Rating.questionable, Rating.explicit});
        case ('rating', 'safe'):
          ratings.addAll(_safe);
          native = false;
        case ('is', _) when value.length < 2:
          return null;
        case _:
          final rating = Rating.parse(value);
          if (rating == Rating.unknown) return null;
          ratings.add(rating);
      }
    }

    return _RatingFilter(
      ratings,
      negated: match.group(1)!.isNotEmpty,
      worksOnDanbooru: native,
    );
  }

  final Set<Rating> ratings;
  final bool negated;
  final bool worksOnDanbooru;
}

class _Sort {
  const _Sort({
    required this.metatag,
    required this.field,
    required this.ascending,
    this.seed,
  });

  static _Sort? parse(String tag) {
    final match = RegExp(r'^(order|sort):(.+)$').firstMatch(tag.toLowerCase());
    if (match == null) return null;

    final metatag = match.group(1)!;
    final value = match.group(2)!;
    if (metatag == 'sort') {
      final parts = value.split(':');
      return _Sort(
        metatag: metatag,
        field: parts.first,
        ascending: parts.length > 1 && parts[1] == 'asc',
        seed: parts.first == 'random' && parts.length > 1 ? parts[1] : null,
      );
    }

    final field = value.replaceFirst(RegExp(r'_(asc|desc)$'), '');
    return _Sort(
      metatag: metatag,
      field: field == 'change' ? 'updated' : field,
      // IDs start with the oldest there.
      ascending: value.endsWith('_asc') || value == 'id',
    );
  }

  final String metatag;
  final String field;
  final bool ascending;
  final String? seed;

  String? writeFor(SearchDialect dialect) {
    final name = dialect.sorts[field];
    if (name == null) return null;

    return switch ((dialect.sortMetatag, field)) {
      ('order', 'random') => 'order:random',
      ('order', 'id') => ascending ? 'order:id' : 'order:id_desc',
      ('order', _) => ascending ? 'order:${name}_asc' : 'order:$name',
      (_, 'random') => 'sort:random',
      _ => 'sort:$name:${ascending ? 'asc' : 'desc'}',
    };
  }
}

/// A number between two ends, such as `score:10..20`.
class _Range {
  const _Range({required this.lowerEnd, this.max});

  static _Range? parse(String tag) {
    final match = RegExp(
      r'^([a-z]+):(\d*)(\.{2,3})(\d*)$',
    ).firstMatch(tag.toLowerCase());
    final metatag = match?.group(1);
    if (match == null || !MaxValue._metatags.contains(metatag)) return null;

    final min = match.group(2)!;
    final max = match.group(4)!;
    final exclusive = match.group(3) == '...';

    return switch ((min, max)) {
      ('', '') => null,
      (_, '') => _Range(lowerEnd: '$metatag:>=$min'),
      ('', _) => _Range(lowerEnd: '$metatag:${exclusive ? '<' : '<='}$max'),
      _ => _Range(
        lowerEnd: '$metatag:>=$min',
        max: MaxValue(metatag!, int.parse(max), exclusive: exclusive),
      ),
    };
  }

  /// All that fits in one filter.
  final String lowerEnd;
  final MaxValue? max;
}
