// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:booru_clients/core.dart';
import 'package:flutter/services.dart';

// Package imports:
import 'package:booru_clients/gelbooru.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rich_text_controller/rich_text_controller.dart';

// Project imports:
import 'tags/metatags.dart';
import '../../core/bookmarks/providers.dart';
import '../../core/boorus/defaults/types.dart';
import '../../core/comments/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/downloads/urls/providers.dart';
import '../../core/downloads/urls/types.dart';
import '../../core/configs/create/create.dart';
import '../../core/configs/gesture/types.dart';
import '../../core/downloads/filename/types.dart';
import '../../core/haptics/types.dart';
import '../../core/notes/note/types.dart';
import '../../core/posts/favorites/types.dart';
import '../../core/posts/favorites/widgets.dart';
import '../../core/posts/listing/types.dart';
import '../../core/posts/post/providers.dart';
import '../../core/posts/post/types.dart';
import '../../core/search/queries/types.dart';
import '../../core/settings/providers.dart';
import '../../core/tags/autocompletes/types.dart';
import '../../core/tags/edit/types.dart';
import '../../core/tags/metatag/types.dart';
import '../../core/tags/tag/types.dart';
import '../gelbooru/tags/editor.dart';
import 'client_provider.dart';
import 'comments/providers.dart';
import 'configs/providers.dart';
import 'favorites/providers.dart';
import 'gelbooru_v2_provider.dart';
import 'notes/providers.dart';
import 'posts/parser.dart';
import 'posts/providers.dart';
import 'posts/types.dart';
import 'syntax/providers.dart';
import 'tags/providers.dart';
import 'tags/query_language.dart';

class GelbooruV2Repository extends BooruRepositoryDefault {
  const GelbooruV2Repository({required this.ref});

  @override
  final Ref ref;

  @override
  Map<String, String> extraHttpHeaders(BooruConfigAuth config) {
    return {
      'Referer': config.url,
    };
  }

  @override
  PostRepository<Post> post(BooruConfigSearch config) {
    return ref.read(gelbooruV2PostRepoProvider(config));
  }

  @override
  PostsOrError<Post>? favoritePosts(
    Ref ref,
    BooruConfigSearch config,
    int page,
  ) {
    final login = config.auth.login;
    if (login == null || login.isEmpty) return null;

    final endpoint = ref
        .read(gelbooruV2Provider)
        .getCapabilitiesForSite(config.auth.url)
        ?.favorites
        ?.endpointType;

    return switch (endpoint) {
      EndpointType.html =>
        ref
            .read(gelbooruV2FavoritesPostRepoProvider((config, login)))
            .getPosts('', page),
      _ =>
        ref
            .read(gelbooruV2PostRepoProvider(config))
            .getPosts('fav:$login', page, limit: 100),
    };
  }

  @override
  AutocompleteRepository autocomplete(BooruConfigAuth config) {
    return ref.read(gelbooruV2AutocompleteRepoProvider(config));
  }

  @override
  NoteRepository note(BooruConfigAuth config) {
    return ref.read(gelbooruV2NoteRepoProvider(config));
  }

  @override
  BooruSiteValidator? siteValidator(BooruConfigAuth config) {
    final dio = ref.watch(gelbooruV2DioProvider(config));

    return () => GelbooruV2Client(
      baseUrl: config.url,
      dio: dio,
      userId: config.login,
      apiKey: config.apiKey,
    ).getPosts().then((value) => true);
  }

  @override
  TagQueryComposer tagComposer(BooruConfigSearch config) {
    return ref.watch(gelbooruV2TagQueryComposerProvider(config));
  }

  @override
  PostLinkGenerator postLinkGenerator(BooruConfigAuth config) {
    return IndexPhpPostLinkGenerator(baseUrl: config.url);
  }

  @override
  TextMatcher? queryMatcher(BooruConfigAuth config) {
    return ref.watch(gelbooruV2QueryMatcherProvider(config));
  }

  @override
  DownloadFilenameGenerator downloadFilenameBuilder(BooruConfigAuth config) {
    return DownloadFileNameBuilder<GelbooruV2Post>(
      defaultFileNameFormat: kDefaultCustomDownloadFileNameFormat,
      defaultBulkDownloadFileNameFormat: kDefaultCustomDownloadFileNameFormat,
      sampleData: kDanbooruPostSamples,
      tokenHandlers: [
        WidthTokenHandler(),
        HeightTokenHandler(),
        AspectRatioTokenHandler(),
        MPixelsTokenHandler(),
      ],
      asyncTokenHandlers: [
        AsyncTokenHandler(
          ClassicTagsTokenResolver(
            tagExtractor: tagExtractor(config),
          ),
        ),
      ],
    );
  }

  // Other sites run the same software, but editing was only made for this one.
  @override
  TagEditor? tagEditor(BooruConfigAuth config) =>
      siteHostOf(config.url) == 'rule34.xxx'
      ? GelbooruTagEditor(
          ref.watch(gelbooruV2ClientProvider(config)),
          onSaved: (postId) =>
              ref.invalidate(gelbooruV2TagsFromIdProvider((config, postId))),
        )
      : null;

  @override
  TagExtractor tagExtractor(BooruConfigAuth config) {
    return ref.watch(gelbooruV2TagExtractorProvider(config));
  }

  @override
  CommentRepository comment(BooruConfigAuth config) {
    return ref.watch(gelbooruV2CommentRepoProvider(config));
  }

  @override
  FavoriteRepository favorite(BooruConfigAuth config) {
    return ref.watch(gelbooruV2FavoriteRepoProvider(config));
  }

  bool _listsThumbnailsOnly(BooruConfigAuth config) =>
      ref
          .watch(gelbooruV2Provider)
          .getCapabilitiesForSite(config.url)
          ?.posts
          ?.thumbnailOnly ??
      false;

  // Only listed posts know which page they were on.
  @override
  bool isPartialPost(BooruConfigAuth config, Post post) =>
      post.metadata != null && _listsThumbnailsOnly(config);

  @override
  Future<Post?> fetchPost(BooruConfigAuth config, String sitePostId) async {
    final id = int.tryParse(sitePostId);
    if (id == null) return null;

    final post = await ref.read(gelbooruV2ClientProvider(config)).getPost(id);

    return post == null
        ? null
        : gelbooruV2PostDtoToGelbooruPostNoMetadata(
            post,
            ref.read(gelbooruV2PostImageUrlResolverProvider),
          );
  }

  @override
  Future<Post> completePost(BooruConfigAuth config, Post post) async =>
      switch ((await super.completePost(config, post), post)) {
        (final GelbooruV2Post full, final GelbooruV2Post listed)
            when !identical(full, listed) =>
          full.withListedDetails(listed),
        (final full, _) => full,
      };

  @override
  DownloadFileUrlExtractor downloadFileUrlExtractor(BooruConfigAuth config) =>
      _listsThumbnailsOnly(config)
      ? _FullPostUrlExtractor(this, config)
      : super.downloadFileUrlExtractor(config);

  @override
  GridThumbnailUrlGenerator gridThumbnailUrlGenerator(BooruConfigAuth config) {
    return _listsThumbnailsOnly(config)
        ? const DefaultGridThumbnailUrlGenerator.thumbnailOnly()
        : const DefaultGridThumbnailUrlGenerator();
  }

  @override
  ImageUrlResolver imageUrlResolver() {
    return ref.watch(gelbooruV2PostImageUrlResolverProvider);
  }

  @override
  BooruLoginDetails loginDetails(BooruConfigAuth config) {
    return ref.watch(gelbooruV2LoginDetailsProvider(config));
  }

  @override
  bool handlePostGesture(WidgetRef ref, String? action, Post post) =>
      handleGelbooruV2GestureAction(
        action,
        hapticLevel: ref.read(hapticFeedbackLevelProvider),
        onToggleFavorite: () => ref.toggleFavorite(post),
        defaultHandler: () =>
            const PostGestureHandler().handle(ref, action, post),
      );

  @override
  MetatagCatalog metatagCatalog(BooruConfigAuth config) =>
      gelbooruV2MetatagCatalog;

  @override
  MetatagExtractor getMetatagExtractor(BooruConfigAuth config) {
    return ref.watch(gelbooruV2MetatagExtractorProvider(config));
  }

  @override
  QueryLanguage queryLanguage([BooruConfigAuth? config]) =>
      GelbooruV2QueryLanguage(
        metatags: config != null ? getMetatagExtractor(config) : null,
      );
}

bool handleGelbooruV2GestureAction(
  String? action, {
  required HapticFeedbackLevel hapticLevel,
  required bool Function() defaultHandler,
  void Function()? onToggleFavorite,
}) {
  switch (action) {
    case kToggleFavoriteAction:
      onToggleFavorite?.call();
    default:
      return defaultHandler();
  }

  if (hapticLevel.isFull) {
    unawaited(HapticFeedback.selectionClick());
  }

  return true;
}

class _FullPostUrlExtractor implements DownloadFileUrlExtractor {
  const _FullPostUrlExtractor(this._repository, this._config);

  final GelbooruV2Repository _repository;
  final BooruConfigAuth _config;

  @override
  Future<DownloadUrlData?> getDownloadFileUrl({
    required Post post,
    required String quality,
  }) async {
    final id = post.sitePostId;
    final full =
        quality != 'preview' &&
            id != null &&
            _repository.isPartialPost(_config, post)
        ? await _repository.fetchPost(_config, id)
        : null;

    return const UrlInsidePostExtractor().getDownloadFileUrl(
      post: full ?? post,
      quality: quality,
    );
  }
}
