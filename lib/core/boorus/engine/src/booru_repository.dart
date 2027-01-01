// Dart imports:
import 'dart:typed_data';

// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rich_text_controller/rich_text_controller.dart';

// Project imports:
import '../../../image_search/types.dart';
import '../../../blacklists/types.dart';
import '../../../comments/types.dart';
import '../../../configs/config/types.dart';
import '../../../configs/create/create.dart';
import '../../../downloads/filename/types.dart';
import '../../../downloads/urls/types.dart';
import '../../../errors/types.dart';
import '../../../notes/note/types.dart';
import '../../../posts/count/types.dart';
import '../../../posts/details/types.dart';
import '../../../posts/favorites/types.dart';
import '../../../posts/listing/types.dart';
import '../../../posts/post/types.dart';
import '../../../posts/rating/types.dart';
import '../../../search/queries/types.dart';
import '../../../tags/autocompletes/types.dart';
import '../../../tags/edit/types.dart';
import '../../../tags/metatag/types.dart';
import '../../../tags/tag/colors.dart';
import '../../../tags/tag/types.dart';
import '../../../text_markup/types.dart';
import 'booru_builder_types.dart';

abstract class BooruRepository {
  Ref get ref;

  PostCountRepository? postCount(BooruConfigSearch config);
  PostRepository<Post> post(BooruConfigSearch config);
  AutocompleteRepository autocomplete(BooruConfigAuth config);
  NoteRepository note(BooruConfigAuth config);
  TagRepository tag(BooruConfigAuth config);
  DownloadFileUrlExtractor downloadFileUrlExtractor(BooruConfigAuth config);
  FavoriteRepository favorite(BooruConfigAuth config);

  /// Whether the post is now a favorite, or null if the profile can't favorite.
  ///
  /// Takes the caller's [ref], since the providers it reads depend on the
  /// registry that owns this repository.
  Future<bool?> addToFavorites(Ref ref, BooruConfigAuth config, Post post);

  /// Like [addToFavorites], but throws the reason if it doesn't work.
  Future<void> favoriteOrThrow(Ref ref, BooruConfigAuth config, Post post);

  /// The account's own favorites, or null if the site can't list them.
  PostsOrError<Post>? favoritePosts(
    Ref ref,
    BooruConfigSearch config,
    int page,
  );

  /// Whether the post was removed, or null if the profile can't favorite.
  Future<bool?> removeFromFavorites(
    Ref ref,
    BooruConfigAuth config,
    Post post,
  );

  /// Whether [post] was listed without the link of its file, which then has to
  /// come from [completePost].
  bool isPartialPost(BooruConfigAuth config, Post post);

  /// Loads a single post by its ID on the site. Null if it isn't there, or if
  /// the site isn't one that needs it.
  Future<Post?> fetchPost(BooruConfigAuth config, String sitePostId);

  /// Loads what the listing left out of a [isPartialPost]. Fails if the site
  /// doesn't have it.
  Future<Post> completePost(BooruConfigAuth config, Post post);

  /// Null if the tags of posts can't be edited.
  TagEditor? tagEditor(BooruConfigAuth config);

  /// Whether [findTags] works. Only for sites that tell apart what a tag stands
  /// for, and know other names of it.
  bool get canFindTags;

  /// Tags that fit a name, also by another name they have. Fails if the site
  /// can't be asked.
  Future<List<FoundTag>> findTags(Ref ref, BooruConfigAuth config, String name);

  /// Characters of the series with this tag, the most drawn ones first. Works
  /// where [canFindTags] is true.
  Future<List<FoundTag>> findCharacters(
    Ref ref,
    BooruConfigAuth config,
    String tag,
  );

  /// Address of a small, safe picture that shows what a tag stands for. Null if
  /// there is none. Works where [canFindTags] is true.
  Future<String?> findPicture(Ref ref, BooruConfigAuth config, String tag);

  Future<bool> canAddToFavorites(Ref ref, BooruConfigAuth config);

  /// Watches whether the post is a favorite. Null while that isn't known.
  bool? favoriteStatus(Ref ref, BooruConfigAuth config, Post post);

  /// Whether the profile can use the site's own search by image, or null if
  /// the site has none.
  bool? canSearchByImage(BooruConfigAuth config);

  Future<List<ImageMatch>> searchByImage(
    Ref ref,
    BooruConfigAuth config,
    Uint8List image,
  );

  /// Addresses of the pictures behind a [link] to another site, for sites that
  /// can read others. Empty if there are none.
  Future<List<String>> imagesBehind(
    Ref ref,
    BooruConfigAuth config,
    Uri link,
  );
  BlacklistTagRefRepository blacklistTagRef(BooruConfigAuth config);
  BooruSiteValidator? siteValidator(BooruConfigAuth config);
  TagQueryComposer tagComposer(BooruConfigSearch config);
  PostLinkGenerator postLinkGenerator(BooruConfigAuth config);
  ImageUrlResolver imageUrlResolver();
  GridThumbnailUrlGenerator gridThumbnailUrlGenerator(BooruConfigAuth config);
  TagColorGenerator tagColorGenerator();
  DownloadFilenameGenerator downloadFilenameBuilder(BooruConfigAuth config);
  TextMatcher? queryMatcher(BooruConfigAuth config);
  TagExtractor tagExtractor(BooruConfigAuth config);
  MetatagExtractor? getMetatagExtractor(BooruConfigAuth config);
  QueryLanguage queryLanguage([BooruConfigAuth? config]);
  MetatagCatalog? metatagCatalog(BooruConfigAuth config);
  CommentRepository comment(BooruConfigAuth config);
  TextMarkupRepository? textMarkup(BooruConfigAuth config);
  Dio dio(BooruConfigAuth config);
  Map<String, String> extraHttpHeaders(BooruConfigAuth config);
  AppErrorTranslator appErrorTranslator(BooruConfigAuth config);
  BooruLoginDetails loginDetails(BooruConfigAuth config);
  MediaUrlResolver mediaUrlResolver(BooruConfigAuth config);
  GranularRatingFilterer? granularRatingFilterer(BooruConfigSearch config);
  Set<Rating> getGranularRatingOptions(BooruConfigAuth config);
  bool handlePostGesture(WidgetRef ref, String? action, Post post);
  CommentExtractor commentExtractor(BooruConfigAuth config);
  DownloadSourceProvider? downloadSource(BooruConfigAuth config);
}
