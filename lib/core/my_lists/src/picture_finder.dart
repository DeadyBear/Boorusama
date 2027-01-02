// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../boorus/engine/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../errors/types.dart';
import '../../images/types.dart';
import '../../multi_search/types.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/listing/providers.dart';
import '../../posts/listing/types.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/types.dart';
import '../../posts/rating/types.dart';
import '../../search/queries/providers.dart';
import 'picture_settings.dart';

String _idOf(Post post) => post.sitePostId ?? '${post.id}';

/// A picture on one of the user's sites, by the ID of its profile, and the post
/// it is from.
typedef SitePicture = ({int siteId, String url, String postId});

typedef PictureFinder = Future<SitePicture?> Function(String tag);

/// The site that is used unless the user chose one: the one that finds the tags
/// of titles, as its names are sure to be right.
final defaultPictureSiteProvider = Provider<BooruConfig?>((ref) {
  final registry = ref.watch(booruEngineRegistryProvider);
  final sites = ref.watch(booruConfigProvider);

  return sites.firstWhereOrNull(
        (e) => registry.getRepository(e.auth.booruType)?.canFindTags ?? false,
      ) ??
      sites.firstOrNull;
});

/// Finds a picture of what a tag stands for. Fails if the site can't be asked.
final pictureFinderProvider = Provider<PictureFinder>((ref) {
  final settings = ref.watch(pictureSettingsProvider);
  final defaultSite = ref.watch(defaultPictureSiteProvider);
  final chosen = ref
      .watch(booruConfigProvider)
      .firstWhereOrNull((e) => e.id == settings.siteId);
  // Another site may have the tag when the chosen one doesn't.
  final sites = {?chosen, ?defaultSite};
  // How many kinds of searches each site turned down, to not ask in vain again.
  final refused = <int, int>{};

  return (tag) async {
    for (final site in sites) {
      final post = await _findPost(ref, site, tag, settings, refused);
      if (post == null) continue;

      return (
        siteId: site.id,
        url: _urlOf(ref, site, post),
        postId: _idOf(post),
      );
    }
    return null;
  };
});

/// Whether the user has hidden a post of a site, by the ID the site gave it.
bool _isHidden(Ref ref, BooruConfig site, String postId) => ref
    .read(hiddenPostsProvider(site.auth.hiddenPostsSite))
    .contains(int.tryParse(postId));

/// Whether the user has hidden the post of a picture.
bool isPictureHidden(Ref ref, SitePicture picture) => switch (ref
    .read(booruConfigProvider)
    .firstWhereOrNull((e) => e.id == picture.siteId)) {
  null => false,
  final site => _isHidden(ref, site, picture.postId),
};

/// Gets the post of a picture. Fails if the site can't be asked, and is null if
/// it's gone.
final pictureSourceProvider =
    Provider<Future<PostCopy?> Function(SitePicture picture)>(
      (ref) => (picture) async {
        final site = ref
            .read(booruConfigProvider)
            .firstWhereOrNull((e) => e.id == picture.siteId);
        if (site == null) return null;

        final repo = ref
            .read(booruEngineRegistryProvider)
            .getRepository(site.auth.booruType);
        final post =
            // Some sites have IDs that only this understands.
            await repo?.fetchPost(site.auth, picture.postId) ??
            (await ref
                    .read(postRepoProvider(site.search))
                    .getPost(PostId.from(picture.postId))
                    .run())
                .fold((error) => throw error, (post) => post);

        return post == null ? null : (site: site, post: post);
      },
    );

Future<Post?> _findPost(
  Ref ref,
  BooruConfig site,
  String tag,
  PictureSettings settings,
  Map<int, int> refused,
) async {
  final dialect = SearchDialect.of(site.auth.booruType);
  final translator = QueryTranslator(
    dialect: dialect,
    site: site.tagNamesKey,
    tagNames: ref.read(translationSettingsProvider).tagNames,
  );
  final language = ref.read(queryLanguageProvider(site.auth));

  Future<Either<BooruError, PostResult<Post>>> search(List<String> tags) => ref
      .read(postRepoProvider(site.search))
      .getPostsFromController(
        multiSearchTags(tags.join(' '), language),
        1,
        limit: settings.limit,
      )
      .run();

  if (settings.usesQuery) {
    final query = translator.translate(
      splitMultiSearchQuery(settings.queryFor(tag)),
    );
    final result = await search(query.tags);

    return result.fold(
      // Asking again won't help if the site doesn't take the search.
      (error) => _isRefusal(error) ? null : throw error,
      // The user decides what comes first.
      (data) => data.posts.firstWhereOrNull(
        (e) =>
            e.thumbnailImageUrl.isNotEmpty &&
            query.accepts(e) &&
            !_isHidden(ref, site, _idOf(e)),
      ),
    );
  }

  // Sites whose filters aren't known only get the tag.
  final rating = dialect == null ? null : _ratingOf(settings);
  final sort = dialect == null ? null : _sortOf(settings);
  // Some accounts can't use that many tags at once. What is left out is made up
  // for by choosing from what was found.
  final attempts = {
    [tag, ?rating, ?sort].join(' '),
    [tag, ?rating].join(' '),
    tag,
  }.toList();

  for (var i = refused[site.id] ?? 0; ; i++) {
    final index = i.clamp(0, attempts.length - 1);
    final result = await search(
      translator.translate(attempts[index].split(' ')).tags,
    );
    if (index < attempts.length - 1 && result.fold(_isRefusal, (_) => false)) {
      refused[site.id] = index + 1;
      continue;
    }

    return result.fold(
      (error) => throw error,
      (data) => choosePicture(
        data.posts.where((e) => !_isHidden(ref, site, _idOf(e))),
        settings,
        wasFiltered: rating != null && attempts[index].contains(' $rating'),
        hasSensitiveRating: dialect?.hasSensitiveRating ?? false,
      ),
    );
  }
}

/// Null for every rating.
String? _ratingOf(PictureSettings settings) => switch (settings.ratings) {
  final all when all.length == kPictureRatings.length => null,
  final one when one.length == 1 => 'rating:${one.single.toFullString()}',
  final some => 'rating:${some.map((e) => e.toShortString()).join(',')}',
};

/// Null for the newest, which come first anyway.
String? _sortOf(PictureSettings settings) => switch (settings.sort) {
  PictureSort.score => 'order:score',
  PictureSort.random => 'order:random',
  PictureSort.newest => null,
};

bool _isRefusal(BooruError error) => switch (error) {
  ServerError(:final httpStatusCode) => switch (httpStatusCode) {
    401 || 403 || 429 => false,
    // Includes searches that take the site too long.
    final code? => code >= 400 && code <= 500,
    null => false,
  },
  _ => false,
};

/// The post to show, preferably of a single character.
Post? choosePicture(
  Iterable<Post> posts,
  PictureSettings settings, {
  required bool wasFiltered,
  required bool hasSensitiveRating,
}) {
  final ratings = {
    ...settings.ratings,
    // Safe is both of these on sites without a sensitive rating.
    if (!hasSensitiveRating &&
        settings.ratings.any(
          (e) => e == Rating.general || e == Rating.sensitive,
        )) ...{
      Rating.general,
      Rating.sensitive,
    },
  };
  final found = [
    for (final post in posts)
      if (post.thumbnailImageUrl.isNotEmpty &&
          (settings.ratings.length == kPictureRatings.length ||
              (post.rating == Rating.unknown
                  // The site went by it, even if it doesn't say.
                  ? wasFiltered
                  : ratings.contains(post.rating))))
        post,
  ];
  final solo = found.where((e) => e.tags.contains('solo')).toList();
  final best = solo.isEmpty ? found : solo;

  return settings.sort == PictureSort.score
      ? maxBy(best, (e) => e.score)
      : best.firstOrNull;
}

String _urlOf(Ref ref, BooruConfig site, Post post) {
  final url = ref
      .read(gridThumbnailUrlGeneratorProvider(site.auth))
      .resolve(
        post,
        settings: const GridThumbnailSettings(
          imageQuality: ImageQuality.low,
          animatedPostsDefaultState: AnimatedPostsDefaultState.static,
          gridSize: GridSize.normal,
        ),
      )
      .url;
  return url.isEmpty ? post.thumbnailImageUrl : url;
}
