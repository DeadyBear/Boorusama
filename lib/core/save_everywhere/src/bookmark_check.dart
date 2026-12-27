// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../account_sync/providers.dart';
import '../../bookmarks/providers.dart';
import '../../bookmarks/types.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../multi_search/types.dart';
import '../../posts/post/types.dart';
import 'bookmark_check_settings.dart';
import 'save_everywhere.dart';

enum BookmarkCheckStatus {
  bookmarked,

  /// The site has the image, or is the one it was picked on.
  notBookmarked,
  looking,
  missing,
  failed,
}

enum LikeCheckStatus {
  looking,
  liked,
  notLiked,

  /// The site has no way to tell, or couldn't be asked.
  unknown,
}

/// Whether an image is bookmarked and liked on one site.
typedef SiteBookmarkCheck = ({
  /// Null for a bookmark of a site without a profile.
  BooruConfig? site,
  String name,
  BookmarkCheckStatus status,

  /// Null if the user can't like there, or the site doesn't have the image.
  LikeCheckStatus? like,

  /// The image on that site, to bookmark it there.
  Post? post,
});

typedef BookmarkCheck = ({List<SiteBookmarkCheck> sites, bool withoutMd5});

/// Looks for bookmarks of the same image on every site. The bookmarks come
/// first, as sites take a moment to say whether they have the image.
final bookmarkCheckProvider = StreamProvider.autoDispose
    .family<BookmarkCheck, (BooruConfigAuth, Post)>((ref, params) async* {
      final (auth, post) = params;
      final settings = ref.watch(bookmarkCheckSettingsProvider);
      var cancelled = false;
      ref.onDispose(() => cancelled = true);

      final saver = ref.read(saveEverywhereProvider);
      final repo = await ref.read(bookmarkRepoProvider.future);
      final bookmarks = await repo.getAllBookmarksOrEmpty(
        imageUrlResolver: (booruId) =>
            ref.read(bookmarkUrlResolverProvider(booruId)),
      );
      final md5 = await saver.md5Of(auth, post);
      if (cancelled) return;

      final ids = {for (final bookmark in bookmarks) bookmark.uniqueId};
      bool isSaved(BooruConfigAuth site, Post post) =>
          ids.contains(BookmarkUniqueId.fromPost(post, site.booruIdHint));

      final hosts = {
        if (md5 != null)
          for (final bookmark in bookmarks)
            if (parseMd5(bookmark.md5) == md5) siteHostOf(bookmark.sourceUrl),
      };
      final here = siteHostOf(auth.url);
      // One profile for each site, starting with the one of the post.
      final sites = {
        for (final site in ref.read(booruConfigProvider).toList().reversed)
          siteHostOf(site.url): site,
      };
      bool isAsked(String host) =>
          host == here || !settings.excluded.contains(host);
      final order = [
        if (sites.containsKey(here)) here,
        ...sites.keys.where((e) => e != here).toList().reversed,
      ];

      final results = <String, SiteBookmarkCheck>{
        for (final host in order)
          host: (
            site: sites[host],
            name: sites[host]!.name,
            status: switch (host) {
              _
                  when hosts.contains(host) ||
                      (host == here && isSaved(auth, post)) =>
                BookmarkCheckStatus.bookmarked,
              _ when host == here => BookmarkCheckStatus.notBookmarked,
              _ => BookmarkCheckStatus.looking,
            },
            like:
                !settings.likes ||
                    !isAsked(host) ||
                    (md5 == null && host != here)
                ? null
                : LikeCheckStatus.looking,
            post: host == here ? post : null,
          ),
        for (final host in hosts)
          if (!sites.containsKey(host))
            host: (
              site: null,
              name: host,
              status: BookmarkCheckStatus.bookmarked,
              like: null,
              post: null,
            ),
      };
      // Bookmarks on this device are shown for every site.
      results.removeWhere(
        (host, e) =>
            e.status == BookmarkCheckStatus.looking &&
            (md5 == null || !isAsked(host)),
      );

      BookmarkCheck check() =>
          (sites: results.values.toList(), withoutMd5: md5 == null);
      yield check();

      final updates = StreamController<void>();
      ref.onDispose(updates.close);

      Future<void> look(String host) async {
        final site = sites[host]!;
        final first = results[host]!;
        var status = first.status;
        var found = first.post;
        void report(LikeCheckStatus? like) {
          if (cancelled) return;
          results[host] = (
            site: site,
            name: site.name,
            status: status,
            like: like,
            post: found,
          );
          updates.add(null);
        }

        var canLike = false;
        if (settings.likes) {
          try {
            canLike = await ref.read(syncCanLikeProvider(site.auth).future);
          } catch (_) {}
        }

        final wasLooking = status == BookmarkCheckStatus.looking;
        if (found == null && md5 != null && (wasLooking || canLike)) {
          try {
            found = await saver
                .findOn(site, md5)
                .timeout(const Duration(seconds: 30));
            if (wasLooking) {
              status = switch (found) {
                null => BookmarkCheckStatus.missing,
                // Older bookmarks may not have an MD5.
                final post when isSaved(site.auth, post) =>
                  BookmarkCheckStatus.bookmarked,
                _ => BookmarkCheckStatus.notBookmarked,
              };
            }
          } catch (_) {
            if (wasLooking) status = BookmarkCheckStatus.failed;
            report(canLike ? LikeCheckStatus.unknown : null);
            return;
          }
        }
        final copy = found;
        if (!canLike || copy == null) {
          report(null);
          return;
        }

        report(LikeCheckStatus.looking);
        try {
          final liked = await saver
              .isLiked(site, copy)
              .timeout(const Duration(seconds: 30));
          report(switch (liked) {
            true => LikeCheckStatus.liked,
            false => LikeCheckStatus.notLiked,
            null => LikeCheckStatus.unknown,
          });
        } catch (_) {
          report(LikeCheckStatus.unknown);
        }
      }

      unawaited(
        Future.wait([
          for (final MapEntry(key: host, value: result) in results.entries)
            if (result.like != null ||
                result.status == BookmarkCheckStatus.looking)
              look(host),
        ]).whenComplete(() {
          if (!cancelled) updates.close();
        }),
      );
      await for (final _ in updates.stream) {
        yield check();
      }
    });
