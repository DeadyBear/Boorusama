// Dart imports:
import 'dart:typed_data';
import 'dart:async';

// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:booru_clients/danbooru.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:rich_text_controller/rich_text_controller.dart';

// Project imports:
import '../../core/image_search/types.dart';
import 'posts/favorites/types.dart';
import '../../core/posts/favorites/providers.dart';
import '../../core/blacklists/types.dart';
import '../../core/boorus/defaults/types.dart';
import '../../core/boorus/engine/types.dart';
import '../../core/comments/types.dart';
import '../../core/configs/config/providers.dart';
import '../../core/configs/config/types.dart';
import '../../core/configs/create/create.dart';
import '../../core/configs/gesture/types.dart';
import '../../core/downloads/downloader/providers.dart';
import '../../core/downloads/filename/providers.dart';
import '../../core/downloads/filename/types.dart';
import '../../core/downloads/urls/types.dart';
import '../../core/errors/providers.dart';
import '../../core/errors/types.dart';
import '../../core/haptics/types.dart';
import '../../core/images/providers.dart';
import '../../core/notes/note/types.dart';
import '../../core/posts/count/types.dart';
import '../../core/posts/details/types.dart';
import '../../core/posts/details_parts/widgets.dart';
import '../../core/posts/favorites/types.dart';
import '../../core/posts/favorites/widgets.dart';
import '../../core/posts/listing/types.dart';
import '../../core/posts/post/providers.dart';
import '../../core/posts/post/routes.dart';
import '../../core/posts/post/types.dart';
import '../../core/posts/rating/types.dart';
import '../../core/posts/shares/providers.dart';
import '../../core/posts/sources/types.dart';
import '../../core/search/queries/types.dart';
import '../../core/settings/providers.dart';
import '../../core/tags/autocompletes/types.dart';
import '../../core/tags/metatag/types.dart';
import '../../core/tags/metatag/widgets.dart';
import '../../core/tags/show/routes.dart';
import '../../core/tags/tag/types.dart';
import '../../core/text_markup/types.dart';
import '../../foundation/url_launcher.dart';
import 'autocompletes/providers.dart';
import 'blacklist/providers.dart';
import 'client_provider.dart';
import 'comments/comment/data.dart';
import 'notes/providers.dart';
import 'posts/count/providers.dart';
import 'posts/details/providers.dart';
import 'posts/favorites/providers.dart';
import 'posts/listing/providers.dart';
import 'posts/listing/types.dart';
import 'posts/post/providers.dart';
import 'posts/post/types.dart';
import 'posts/votes/providers.dart';
import 'syntax/providers.dart';
import 'tags/tag/providers.dart';
import 'tags/user_metatags/providers.dart';
import 'text_markup/providers.dart';

/// https://danbooru.donmai.us/wiki_pages/howto:tag
const _kCopyrightCategory = '3';

const _kMaxCharacters = 200;
const _kPicturesToChooseFrom = 20;

/// The best picture of a single character, or of more if there is none.
String? pictureOf(List<PostDto> posts) {
  final pictures = [
    for (final post in posts)
      if (post.mediaAsset?.variants
                  ?.firstWhereOrNull((e) => e.type == '360x360')
                  ?.url ??
              post.previewFileUrl
          case final url?)
        (
          url: url,
          isSolo: post.tagStringGeneral?.split(' ').contains('solo') ?? false,
          score: post.score ?? 0,
        ),
  ];
  final solo = pictures.where((e) => e.isSolo);

  return maxBy(solo.isEmpty ? pictures : solo, (e) => e.score)?.url;
}

/// Characters that belong to a series. Others are drawn with it at times, such
/// as in crossovers: most of their posts, and of those of the series, are
/// without the other.
List<FoundTag> charactersOf(RelatedTagDto related) => [
  for (final item in related.relatedTags ?? const <TagDetailDto>[])
    if (item.tag?.name case final name?
        when (item.overlapCoefficient ?? 1) >= 0.3 ||
            (item.frequency ?? 0) >= 0.05)
      (
        name: name,
        alias: null,
        isSeries: false,
        postCount: item.tag?.postCount ?? 0,
      ),
];

class DanbooruRepository extends BooruRepositoryDefault {
  const DanbooruRepository({
    required this.ref,
  });

  @override
  final Ref ref;

  @override
  PostCountRepository? postCount(BooruConfigSearch config) {
    return ref.read(danbooruPostCountRepoProvider(config));
  }

  @override
  PostRepository<Post> post(BooruConfigSearch config) {
    return ref.read(danbooruPostRepoProvider(config));
  }

  @override
  PostsOrError<Post>? favoritePosts(
    Ref ref,
    BooruConfigSearch config,
    int page,
  ) => switch (config.auth.login) {
    final login? when login.isNotEmpty =>
      ref
          .read(danbooruPostRepoProvider(config))
          .getPosts(
            buildFavoriteQuery(login),
            page,
            limit: 200,
            options: PostFetchOptions.raw,
          ),
    _ => null,
  };

  @override
  Future<void> favoriteOrThrow(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  ) async {
    if (!await canAddToFavorites(ref, config)) {
      throw ServerError(httpStatusCode: 401, message: 'Not logged in');
    }

    await ref
        .read(danbooruClientProvider(config))
        .addToFavoritesOrThrow(postId: post.id);
    ref.read(favoritesProvider(config).notifier).preloadInternal([
      post,
    ], selfFavorited: (_) => true);
  }

  @override
  AutocompleteRepository autocomplete(BooruConfigAuth config) {
    return ref.read(danbooruAutocompleteRepoProvider(config));
  }

  @override
  NoteRepository note(BooruConfigAuth config) {
    return ref.read(danbooruNoteRepoProvider(config));
  }

  @override
  TagRepository tag(BooruConfigAuth config) {
    return ref.read(danbooruTagRepoProvider(config));
  }

  @override
  FavoriteRepository favorite(BooruConfigAuth config) {
    return ref.watch(danbooruFavoriteRepoProvider(config));
  }

  // The site refuses searches from anyone who isn't logged in.
  @override
  bool? canSearchByImage(BooruConfigAuth config) =>
      (config.login?.isNotEmpty ?? false) &&
      (config.apiKey?.isNotEmpty ?? false);

  @override
  bool get canFindTags => true;

  @override
  Future<List<FoundTag>> findTags(
    Ref ref,
    BooruConfigAuth config,
    String name,
  ) async {
    final tags = await ref
        .read(danbooruClientProvider(config))
        .findTags(name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_'));

    return [
      for (final tag in tags)
        if (tag.value case final value? when tag.category != null)
          (
            name: value,
            alias: tag.antecedent,
            isSeries: '${tag.category}' == _kCopyrightCategory,
            postCount: tag.postCount ?? 0,
          ),
    ];
  }

  @override
  Future<List<FoundTag>> findCharacters(
    Ref ref,
    BooruConfigAuth config,
    String tag,
  ) async => charactersOf(
    await ref
        .read(danbooruClientProvider(config))
        .getRelatedTag(
          query: tag,
          category: TagCategory.character,
          order: RelatedType.frequency,
          limit: _kMaxCharacters,
        ),
  );

  @override
  Future<String?> findPicture(
    Ref ref,
    BooruConfigAuth config,
    String tag,
  ) async => pictureOf(
    // Free accounts can search for two tags.
    await ref
        .read(danbooruClientProvider(config))
        .getPosts(tags: [tag, 'rating:general'], limit: _kPicturesToChooseFrom),
  );

  @override
  Future<List<ImageMatch>> searchByImage(
    Ref ref,
    BooruConfigAuth config,
    Uint8List image,
  ) async {
    final List<IqdbResultDto> results;
    try {
      results = await ref
          .read(danbooruClientProvider(config))
          .searchByImage(image);
    } on DioException catch (e) {
      throw ServerError(
        httpStatusCode: e.response?.statusCode,
        message: e.message ?? '',
      );
    }

    return [
      for (final result in results)
        if ((result.post, result.score) case (final post?, final score?))
          (post: postDtoToPostNoMetadata(post), similarity: score),
    ];
  }

  @override
  Future<List<String>> imagesBehind(
    Ref ref,
    BooruConfigAuth config,
    Uri link,
  ) async {
    final source = await ref
        .read(danbooruClientProvider(config))
        .getSource(link.toString());

    return source.imageUrls ?? const [];
  }

  @override
  BlacklistTagRefRepository blacklistTagRef(BooruConfigAuth config) {
    return DanbooruBlacklistTagRepository(
      ref,
      config,
    );
  }

  @override
  BooruSiteValidator? siteValidator(BooruConfigAuth config) {
    final dio = ref.watch(danbooruDioProvider(config));

    return () => DanbooruClient(
      baseUrl: config.url,
      dio: dio,
      login: config.login,
      apiKey: config.apiKey,
    ).getPosts().then((value) => true);
  }

  @override
  TagQueryComposer tagComposer(BooruConfigSearch config) {
    return ref.watch(danbooruTagQueryComposerProvider(config));
  }

  @override
  PostLinkGenerator postLinkGenerator(BooruConfigAuth config) {
    return PluralPostLinkGenerator(baseUrl: config.url);
  }

  @override
  GridThumbnailUrlGenerator gridThumbnailUrlGenerator(BooruConfigAuth config) {
    return const DanbooruGridThumbnailUrlGenerator();
  }

  @override
  TextMatcher queryMatcher(BooruConfigAuth config) {
    return ref.watch(danbooruQueryMatcherProvider);
  }

  @override
  DownloadFilenameGenerator downloadFilenameBuilder(BooruConfigAuth config) {
    return DownloadFileNameBuilder<DanbooruPost>(
      defaultFileNameFormat: kBoorusamaCustomDownloadFileNameFormat,
      defaultBulkDownloadFileNameFormat:
          kBoorusamaBulkDownloadCustomFileNameFormat,
      sampleData: kDanbooruPostSamples,
      tokenHandlers: [
        WidthTokenHandler(),
        HeightTokenHandler(),
        AspectRatioTokenHandler(),
        TokenHandler('artist', (post, config) => post.artistTags.join(' ')),
        TokenHandler(
          'character',
          (post, config) => post.characterTags.join(' '),
        ),
        TokenHandler(
          'copyright',
          (post, config) => post.copyrightTags.join(' '),
        ),
        TokenHandler('general', (post, config) => post.generalTags.join(' ')),
        TokenHandler('meta', (post, config) => post.metaTags.join(' ')),
        MPixelsTokenHandler(),
      ],
    );
  }

  @override
  TagExtractor tagExtractor(BooruConfigAuth config) {
    return ref.watch(danbooruTagExtractorProvider(config));
  }

  @override
  CommentRepository comment(BooruConfigAuth config) {
    return ref.watch(danbooruCommentRepoProvider(config));
  }

  @override
  TextMarkupRepository? textMarkup(BooruConfigAuth config) {
    return ref.watch(danbooruTextMarkupRepositoryProvider(config));
  }

  @override
  Dio dio(BooruConfigAuth config) {
    return ref.watch(danbooruDioProvider(config));
  }

  @override
  MediaUrlResolver mediaUrlResolver(BooruConfigAuth config) {
    return ref.watch(danbooruMediaUrlResolverProvider(config));
  }

  @override
  MetatagCatalog metatagCatalog(BooruConfigAuth config) =>
      danbooruMetatagCatalog;

  @override
  MetatagExtractor? getMetatagExtractor(BooruConfigAuth config) {
    return ref.watch(danbooruMetatagExtractorProvider(config));
  }

  @override
  AppErrorTranslator appErrorTranslator(BooruConfigAuth config) =>
      TagLimitErrorTranslator(
        base: ref.watch(defaultAppErrorTranslatorProvider),
        catalog: danbooruMetatagCatalog,
      );

  @override
  GranularRatingFilterer? granularRatingFilterer(BooruConfigSearch config) =>
      (post, config) => switch (config.filter.ratingFilter) {
        BooruConfigRatingFilter.none => false,
        BooruConfigRatingFilter.hideNSFW => post.rating != Rating.general,
        BooruConfigRatingFilter.hideExplicit => post.rating.isNSFW(),
        BooruConfigRatingFilter.custom =>
          config.filter.granularRatingFiltersWithoutUnknown.toOption().fold(
            () => false,
            (ratings) => ratings.contains(post.rating),
          ),
      };

  @override
  Set<Rating> getGranularRatingOptions(
    BooruConfigAuth config,
  ) => {
    Rating.explicit,
    Rating.questionable,
    Rating.sensitive,
    Rating.general,
  };

  @override
  bool handlePostGesture(WidgetRef ref, String? action, Post post) =>
      handleDanbooruGestureAction(
        action,
        hapticLevel: ref.read(hapticFeedbackLevelProvider),
        onDownload: () => ref
            .read(
              downloadNotifierProvider(
                ref.read(
                  downloadNotifierParamsProvider((
                    ref.readConfigAuth,
                    ref.readConfigDownload,
                  )),
                ),
              ).notifier,
            )
            .download(post),
        onShare: () => ref
            .read(shareProvider)
            .sharePost(
              post,
              ref.readConfigAuth,
              context: ref.context,
              configViewer: ref.readConfigViewer,
              download: ref.readConfigDownload,
              filenameBuilder: ref.read(
                downloadFilenameBuilderProvider(ref.readConfigAuth),
              ),
              imageCacheManager: ref.read(defaultImageCacheManagerProvider),
            ),
        onToggleBookmark: () => ref.toggleBookmark(post),
        onViewTags: () => goToShowTaglistPage(
          ref,
          post,
          auth: ref.readConfigAuth,
        ),
        onViewOriginal: () => goToOriginalImagePage(ref, post),
        onOpenSource: () => post.source.whenWeb(
          (source) => launchExternalUrlString(
            source.url,
            launcher: ref.read(externalUrlLauncherProvider),
          ),
          () => false,
        ),
        onToggleFavorite: () => ref.toggleFavorite(post),
        onUpvote: () => ref.danbooruUpvote(post.id),
        onDownvote: () => ref.danbooruDownvote(post.id),
        onEdit: () => castOrNull<DanbooruPost>(post).toOption().fold(
          () => false,
          (post) => ref.danbooruEdit(post),
        ),
        onStartSlideshow: () =>
            PostDetailsPageViewScope.maybeOf(ref.context)?.startSlideshow(),
      );

  @override
  DownloadSourceProvider? downloadSource(BooruConfigAuth config) {
    return const DanbooruDownloadSource();
  }
}

bool handleDanbooruGestureAction(
  String? action, {
  required HapticFeedbackLevel hapticLevel,
  void Function()? onDownload,
  void Function()? onShare,
  void Function()? onToggleBookmark,
  void Function()? onViewTags,
  void Function()? onViewOriginal,
  void Function()? onOpenSource,
  void Function()? onToggleFavorite,
  void Function()? onUpvote,
  void Function()? onDownvote,
  void Function()? onEdit,
  void Function()? onStartSlideshow,
}) {
  switch (action) {
    case kToggleFavoriteAction:
      onToggleFavorite?.call();
    case kUpvoteAction:
      onUpvote?.call();
    case kDownvoteAction:
      onDownvote?.call();
    case kEditAction:
      onEdit?.call();
    default:
      return handleDefaultGestureAction(
        action,
        onDownload: onDownload,
        onShare: onShare,
        onToggleBookmark: onToggleBookmark,
        onViewTags: onViewTags,
        onViewOriginal: onViewOriginal,
        onOpenSource: onOpenSource,
        hapticLevel: hapticLevel,
        onStartSlideshow: onStartSlideshow,
      );
  }

  if (hapticLevel.isFull) {
    unawaited(HapticFeedback.selectionClick());
  }

  return true;
}
