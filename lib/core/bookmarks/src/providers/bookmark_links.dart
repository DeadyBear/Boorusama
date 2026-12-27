// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../boorus/engine/providers.dart';
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../posts/post/types.dart';
import '../data/providers.dart';
import '../types/bookmark.dart';
import 'bookmark_provider.dart';

final bookmarkLinksProvider = Provider<BookmarkLinks>(BookmarkLinks.new);

/// The bookmark with links that work, for showing it in the grid.
final shownBookmarkProvider = FutureProvider.autoDispose
    .family<Bookmark, Bookmark>((ref, bookmark) {
      var gone = false;
      ref.onDispose(() => gone = true);

      return ref
          .read(bookmarkLinksProvider)
          .usable(
            bookmark,
            shownUrl: bookmark.isVideo
                ? bookmark.thumbnailUrl
                : bookmark.sampleUrl,
            isCancelled: () => gone,
          );
    });

class BookmarkLinksException implements Exception {
  const BookmarkLinksException(this.reason);

  final String reason;

  @override
  String toString() => 'BookmarkLinksException: $reason';
}

/// Renews the links of bookmarks that stopped working, by asking the site for
/// the post again. The bookmark itself stays as it is otherwise.
class BookmarkLinks {
  BookmarkLinks(this._ref);

  static const _maxRequests = 2;

  final Ref _ref;
  final _renewed = <int, Bookmark>{};
  final _running = <int, Future<Bookmark>>{};
  final _waiting = <Completer<void>>[];

  /// Asked for by someone who doesn't cancel.
  final _required = <int>{};
  var _requests = 0;

  /// The newest version of a bookmark that may have been read before.
  Bookmark latest(Bookmark bookmark) => _renewed[bookmark.id] ?? bookmark;

  /// Whether even the newest version has links that don't work.
  bool isStale(Bookmark bookmark) => hasOldLinks(latest(bookmark));

  /// Whether the links of exactly this version don't work.
  bool hasOldLinks(Bookmark bookmark) =>
      _isGuessed(bookmark) ||
      [
        bookmark.originalUrl,
        bookmark.sampleUrl,
        bookmark.thumbnailUrl,
      ].any(isExpiredMediaLink);

  /// Bookmarks saved from Realbooru's listing have links that were only
  /// guessed from the thumbnail. Those are the ones that know their page.
  bool _isGuessed(Bookmark bookmark) =>
      Uri.tryParse(bookmark.sourceUrl)?.host == 'realbooru.com' &&
      bookmark.metadataPage != null;

  /// Doesn't ask the site if [shownUrl] is already stored on the device.
  Future<Bookmark> usable(
    Bookmark bookmark, {
    required String shownUrl,
    bool Function()? isCancelled,
  }) async {
    final newest = latest(bookmark);
    if (!isStale(newest)) return newest;

    final cache = _ref.read(bookmarkImageCacheManagerProvider);
    if (!_isGuessed(newest) &&
        cache != null &&
        await cache.hasImage(shownUrl)) {
      return newest;
    }

    return renew(newest, isCancelled: isCancelled);
  }

  Future<Bookmark> renew(Bookmark bookmark, {bool Function()? isCancelled}) {
    final newest = latest(bookmark);
    if (!isStale(newest)) return Future.value(newest);

    if (isCancelled == null) _required.add(newest.id);
    return _running[newest.id] ??=
        _queued(
          newest,
          isCancelled,
        ).whenComplete(() {
          _running.remove(newest.id);
          _required.remove(newest.id);
        });
  }

  Future<Bookmark> _queued(
    Bookmark bookmark,
    bool Function()? isCancelled,
  ) async {
    if (_requests >= _maxRequests) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _requests++;
    }

    try {
      // Scrolled past while it waited.
      if ((isCancelled?.call() ?? false) && !_required.contains(bookmark.id)) {
        throw const BookmarkLinksException('cancelled');
      }
      return await _renew(bookmark);
    } finally {
      if (_waiting.isEmpty) {
        _requests--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }

  Future<Bookmark> _renew(Bookmark bookmark) async {
    final config = _ref.read(
      firstMatchingConfigBySourceUrlProvider((
        bookmark.booruId,
        bookmark.sourceUrl,
      )),
    );
    final id = bookmark.sitePostId;
    if (config == null || id == null) {
      throw const BookmarkLinksException('no profile or post ID');
    }

    final post = await _ref
        .read(booruEngineRegistryProvider)
        .getRepository(config.auth.booruType)
        ?.fetchPost(config.auth, id);
    if (post == null || post.originalImageUrl.isEmpty) {
      throw const BookmarkLinksException('not available');
    }

    final renewed = bookmark.copyWith(
      thumbnailUrl: post.thumbnailImageUrl.isEmpty
          ? null
          : post.thumbnailImageUrl,
      sampleUrl: post.sampleImageUrl.isEmpty
          ? post.originalImageUrl
          : post.sampleImageUrl,
      originalUrl: post.originalImageUrl,
      format: () => post.format.isEmpty ? bookmark.format : post.format,
      width: post.width > 0 ? post.width : null,
      height: post.height > 0 ? post.height : null,
      md5: post.md5.isEmpty ? null : post.md5,
      metadata: _isGuessed(bookmark) ? const {} : null,
    );
    _renewed[bookmark.id] = renewed;

    // It may have been removed in the meantime.
    final saved = await _ref.read(bookmarkProvider.future);
    if (saved.bookmarks.contains(bookmark.uniqueId)) {
      final repo = await _ref.read(bookmarkRepoProvider.future);
      await repo.updateBookmark(renewed);
    }
    return renewed;
  }
}
