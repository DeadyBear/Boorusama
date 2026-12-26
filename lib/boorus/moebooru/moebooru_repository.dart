// Package imports:
import 'package:booru_clients/moebooru.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rich_text_controller/rich_text_controller.dart';

// Project imports:
import 'client_provider.dart';
import 'tags/metatags.dart';
import '../../core/errors/types.dart';
import '../../core/posts/favorites/providers.dart';
import '../../core/boorus/defaults/types.dart';
import '../../core/comments/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/configs/create/create.dart';
import '../../core/downloads/filename/types.dart';
import '../../core/downloads/urls/types.dart';
import '../../core/http/client/providers.dart';
import '../../core/posts/post/providers.dart';
import '../../core/posts/post/types.dart';
import '../../core/search/queries/types.dart';
import '../../core/tags/autocompletes/types.dart';
import '../../core/tags/metatag/types.dart';
import '../../core/tags/tag/types.dart';
import 'autocompletes/providers.dart';
import 'comments/providers.dart';
import 'configs/providers.dart';
import 'downloads/providers.dart';
import 'posts/providers.dart';
import 'tags/providers.dart';

class MoebooruRepository extends BooruRepositoryDefault {
  const MoebooruRepository({required this.ref});

  @override
  final Ref ref;

  @override
  PostRepository<Post> post(BooruConfigSearch config) {
    return ref.read(moebooruPostRepoProvider(config));
  }

  @override
  PostsOrError<Post>? favoritePosts(
    Ref ref,
    BooruConfigSearch config,
    int page,
  ) => switch (config.auth.login) {
    final login? when login.isNotEmpty =>
      ref
          .read(moebooruPostRepoProvider(config))
          .getPosts('vote:3:$login order:vote', page, limit: 100),
    _ => null,
  };

  // Favorites are votes here, which the shared favorite code doesn't know.
  @override
  Future<bool> canAddToFavorites(Ref ref, BooruConfigAuth config) async =>
      ref.read(moebooruLoginDetailsProvider(config)).hasLogin();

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
        .read(moebooruClientProvider(config))
        .favoritePost(postId: post.id);
    _markFavorite(ref, config, post, favorite: true);
  }

  @override
  Future<bool?> addToFavorites(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  ) async {
    if (!await canAddToFavorites(ref, config)) return null;

    await favoriteOrThrow(ref, config, post);
    return true;
  }

  @override
  Future<bool?> removeFromFavorites(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  ) async {
    if (!await canAddToFavorites(ref, config)) return null;

    await ref
        .read(moebooruClientProvider(config))
        .unfavoritePost(postId: post.id);
    _markFavorite(ref, config, post, favorite: false);
    return true;
  }

  void _markFavorite(
    Ref ref,
    BooruConfigAuth config,
    Post post, {
    required bool favorite,
  }) => ref.read(favoritesProvider(config).notifier).preloadInternal([
    post,
  ], selfFavorited: (_) => favorite);

  @override
  AutocompleteRepository autocomplete(BooruConfigAuth config) {
    return ref.read(moebooruAutocompleteRepoProvider(config));
  }

  @override
  TagRepository tag(BooruConfigAuth config) {
    return ref.read(moebooruTagRepoProvider(config));
  }

  @override
  BooruSiteValidator? siteValidator(BooruConfigAuth config) {
    final dio = ref.watch(defaultDioProvider(config));

    return () => MoebooruClient(
      baseUrl: config.url,
      dio: dio,
      login: config.login,
      passwordHashed: config.apiKey,
    ).getPosts().then((value) => true);
  }

  @override
  TagQueryComposer tagComposer(BooruConfigSearch config) {
    return ref.watch(moebooruTagQueryComposerProvider(config));
  }

  @override
  PostLinkGenerator postLinkGenerator(BooruConfigAuth config) {
    return ShowPostLinkGenerator(baseUrl: config.url);
  }

  @override
  DownloadFilenameGenerator downloadFilenameBuilder(BooruConfigAuth config) {
    return ref.read(moebooruDownloadFilenameGeneratorProvider(config));
  }

  @override
  TagExtractor tagExtractor(BooruConfigAuth config) {
    return ref.watch(moebooruTagExtractorProvider(config));
  }

  @override
  CommentRepository comment(BooruConfigAuth config) {
    return ref.watch(moebooruCommentRepoProvider(config));
  }

  @override
  BooruLoginDetails loginDetails(BooruConfigAuth config) {
    return ref.watch(moebooruLoginDetailsProvider(config));
  }

  @override
  DownloadSourceProvider? downloadSource(BooruConfigAuth config) {
    return const MoebooruDownloadSource();
  }

  @override
  MetatagCatalog metatagCatalog(BooruConfigAuth config) =>
      moebooruMetatagCatalog;

  @override
  MetatagExtractor getMetatagExtractor(BooruConfigAuth config) {
    return ref.watch(moebooruMetatagExtractorProvider);
  }

  @override
  TextMatcher queryMatcher(BooruConfigAuth config) =>
      ref.watch(moebooruQueryMatcherProvider);
}
