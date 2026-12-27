// Package imports:
import 'package:booru_clients/sankaku.dart';
import 'package:coreutils/coreutils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rich_text_controller/rich_text_controller.dart';

// Project imports:
import 'tags/metatags.dart';
import '../../core/boorus/defaults/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/configs/create/create.dart';
import '../../core/downloads/filename/types.dart';
import '../../core/errors/types.dart';
import '../../core/http/client/providers.dart';
import '../../core/posts/post/types.dart';
import '../../core/search/queries/types.dart';
import '../../core/tags/autocompletes/types.dart';
import '../../core/tags/metatag/types.dart';
import '../../core/tags/tag/types.dart';
import 'client_provider.dart';
import 'errors/error_translator.dart';
import 'favorites/providers.dart';
import 'posts/parser.dart';
import 'posts/providers.dart';
import 'posts/types.dart';
import 'search/tag_query_composer.dart';
import 'tags/providers.dart';

class SankakuRepository extends BooruRepositoryDefault {
  const SankakuRepository({required this.ref});

  @override
  final Ref ref;

  @override
  AppErrorTranslator appErrorTranslator(BooruConfigAuth config) =>
      ref.watch(sankakuAppErrorTranslatorProvider);

  @override
  TagQueryComposer tagComposer(BooruConfigSearch config) =>
      ref.watch(sankakuTagQueryComposerProvider(config));

  @override
  PostRepository<Post> post(BooruConfigSearch config) {
    return ref.read(sankakuPostRepoProvider(config));
  }

  @override
  Future<Post?> fetchPost(BooruConfigAuth config, String sitePostId) async {
    final post = await ref
        .read(sankakuClientProvider(config))
        .getPost(id: sitePostId);

    return post == null
        ? null
        : postDtoToPost(post, ref.read(sankakuPseudoIdGeneratorProvider), null);
  }

  @override
  Future<bool?> addToFavorites(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  ) async {
    if (post is! SankakuPost || !ref.read(sankakuCanFavoriteProvider(config))) {
      return null;
    }

    final id = post.sankakuId;
    if (id == null) return null;

    await ref.read(sankakuFavoritesProvider(config).notifier).add(post);

    return ref.read(sankakuFavoritesProvider(config))[id] ?? false;
  }

  @override
  Future<bool?> removeFromFavorites(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  ) async {
    if (post is! SankakuPost || !ref.read(sankakuCanFavoriteProvider(config))) {
      return null;
    }

    final id = post.sankakuId;
    if (id == null) return null;

    await ref.read(sankakuFavoritesProvider(config).notifier).remove(post);

    return !(ref.read(sankakuFavoritesProvider(config))[id] ?? false);
  }

  @override
  Future<bool> canAddToFavorites(Ref ref, BooruConfigAuth config) async =>
      ref.read(sankakuCanFavoriteProvider(config));

  @override
  bool? favoriteStatus(Ref ref, BooruConfigAuth config, Post post) {
    if (post is! SankakuPost) return null;

    final id = post.sankakuId;
    if (id == null) return null;

    return ref.watch(sankakuFavoritesProvider(config))[id];
  }

  @override
  PostsOrError<Post>? favoritePosts(
    Ref ref,
    BooruConfigSearch config,
    int page,
  ) => switch (config.auth.login) {
    final login? when login.isNotEmpty =>
      ref
          .read(sankakuPostRepoProvider(config))
          .getPosts('fav:$login', page, limit: 40),
    _ => null,
  };

  @override
  AutocompleteRepository autocomplete(BooruConfigAuth config) {
    return ref.read(sankakuAutocompleteRepoProvider(config));
  }

  @override
  MetatagCatalog metatagCatalog(BooruConfigAuth config) =>
      kSankakuMetatagCatalog;

  @override
  MetatagExtractor getMetatagExtractor(BooruConfigAuth config) =>
      ref.watch(sankakuMetatagExtractorProvider);

  @override
  TextMatcher queryMatcher(BooruConfigAuth config) =>
      ref.watch(sankakuQueryMatcherProvider);

  @override
  BooruSiteValidator? siteValidator(BooruConfigAuth config) {
    final dio = ref.watch(defaultDioProvider(config));

    return () => SankakuClient(
      baseUrl: config.url,
      dio: dio,
      username: config.login,
      password: config.apiKey,
    ).getPosts().then((value) => true);
  }

  @override
  PostLinkGenerator postLinkGenerator(BooruConfigAuth config) {
    return SankakuPostLinkGenerator(baseUrl: config.url);
  }

  @override
  DownloadFilenameGenerator downloadFilenameBuilder(BooruConfigAuth config) {
    return DownloadFileNameBuilder<SankakuPost>(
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
        TokenHandler(
          'source',
          (post, config) => normalizeUrl(config.downloadUrl),
        ),
      ],
    );
  }

  @override
  TagExtractor tagExtractor(BooruConfigAuth config) {
    return ref.watch(sankakuTagExtractorProvider(config));
  }
}
