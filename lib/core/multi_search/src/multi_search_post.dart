// Flutter imports:
import 'package:flutter/foundation.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../posts/post/types.dart';

/// A post as listed by one of the searched sites.
typedef PostCopy = ({BooruConfig site, Post post});

final _md5Pattern = RegExp(r'^[0-9a-f]{32}$');

/// The post's MD5, or null when the site doesn't provide a real one.
String? md5KeyOf(Post post) => parseMd5(post.md5);

String? parseMd5(String value) => switch (value.trim().toLowerCase()) {
  final md5 when _md5Pattern.hasMatch(md5) => md5,
  _ => null,
};

/// Every known copy of one image. Copies can turn up on later pages.
class PostCopies extends ChangeNotifier {
  PostCopies(PostCopy first, {required this.sites}) : _copies = [first];

  final List<PostCopy> _copies;

  /// The sites that were searched, including ones without a known copy.
  final List<BooruConfig> sites;

  List<PostCopy> get all => List.unmodifiable(_copies);

  Iterable<BooruConfig> get sitesWithoutCopy =>
      sites.where((site) => _copies.every((copy) => copy.site.id != site.id));

  void add(PostCopy copy) {
    final known = _copies.any(
      (e) => e.site.id == copy.site.id && e.post.id == copy.post.id,
    );
    if (known) return;

    _copies.add(copy);
    notifyListeners();
  }

  /// Takes over a more complete version of a known copy.
  void replace(PostCopy copy) {
    final index = _copies.indexWhere(
      (e) => e.site.id == copy.site.id && e.post.id == copy.post.id,
    );
    if (index < 0 || identical(_copies[index].post, copy.post)) return;

    _copies[index] = copy;
    notifyListeners();
  }
}

/// One image in the combined results.
///
/// Post IDs are only unique within a site, so [id] is made up for the list. Use
/// [primary] or [copies] for anything that talks to a site.
class MultiSearchPost extends SimplePost {
  MultiSearchPost({
    required int id,
    required PostCopy primary,
    required List<BooruConfig> sites,
  }) : this._(
         id: id,
         primary: primary,
         copies: PostCopies(primary, sites: sites),
       );

  MultiSearchPost._({
    required super.id,
    required this.primary,
    required this.copies,
  }) : super(
         thumbnailImageUrl: primary.post.thumbnailImageUrl,
         sampleImageUrl: primary.post.sampleImageUrl,
         originalImageUrl: primary.post.originalImageUrl,
         tags: primary.post.tags,
         rating: primary.post.rating,
         hasComment: primary.post.hasComment,
         isTranslated: primary.post.isTranslated,
         hasParentOrChildren: primary.post.hasParentOrChildren,
         source: primary.post.source,
         score: primary.post.score,
         duration: primary.post.duration,
         fileSize: primary.post.fileSize,
         format: primary.post.format,
         hasSound: primary.post.hasSound,
         height: primary.post.height,
         md5: primary.post.md5,
         videoThumbnailUrl: primary.post.videoThumbnailUrl,
         videoUrl: primary.post.videoUrl,
         width: primary.post.width,
         uploaderId: primary.post.uploaderId,
         metadata: primary.post.metadata,
         createdAt: primary.post.createdAt,
         downvotes: primary.post.downvotes,
         uploaderName: primary.post.uploaderName,
         status: primary.post.status,
       );

  /// The same image, showing another one of its copies.
  MultiSearchPost withPrimary(PostCopy primary) =>
      MultiSearchPost._(id: id, primary: primary, copies: copies);

  /// The copy that is shown and downloaded.
  final PostCopy primary;
  final PostCopies copies;

  @override
  String? get sitePostId => primary.post.sitePostId;

  @override
  Set<String>? get artistTags => primary.post.artistTags;

  @override
  Set<String>? get characterTags => primary.post.characterTags;

  @override
  Set<String>? get copyrightTags => primary.post.copyrightTags;
}
