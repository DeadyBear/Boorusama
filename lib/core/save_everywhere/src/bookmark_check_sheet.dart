// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../account_sync/providers.dart';
import '../../bookmarks/providers.dart';
import '../../config_widgets/website_logo.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../posts/post/types.dart';
import 'bookmark_check.dart';

/// Shows which sites the same image is bookmarked on.
class BookmarkCheckContextMenuTile extends ConsumerWidget {
  const BookmarkCheckContextMenuTile({
    required this.post,
    required this.feedbackContext,
    this.config,
    super.key,
  });

  final Post post;

  /// Outlives the menu.
  final BuildContext feedbackContext;

  /// The site of the post, the current one by default.
  final BooruConfigAuth? config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = config ?? ref.watchConfigAuth;

    return KurumiContextMenuTile(
      title: context.t.bookmark_check.entry,
      onTap: () {
        if (!feedbackContext.mounted) return;
        unawaited(
          Kurumi.showModalBottomSheet<void>(
            context: feedbackContext,
            isScrollControlled: true,
            builder: (_) => BookmarkCheckSheet(auth: auth, post: post),
          ),
        );
      },
    );
  }
}

class BookmarkCheckSheet extends ConsumerWidget {
  const BookmarkCheckSheet({required this.auth, required this.post, super.key});

  final BooruConfigAuth auth;
  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.bookmark_check;
    final theme = Theme.of(context);
    final bookmarks = ref.watch(bookmarkProvider).valueOrNull;

    /// Notices bookmarks that were added from here.
    BookmarkCheckStatus statusOf(SiteBookmarkCheck check) => switch ((
      check.site,
      check.post,
    )) {
      (final site?, final post?)
          when bookmarks?.isBookmarked(post, site.auth.booruIdHint) ?? false =>
        BookmarkCheckStatus.bookmarked,
      _ => check.status,
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ref
              .watch(bookmarkCheckProvider((auth, post)))
              .when(
                loading: () => const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t.error, textAlign: TextAlign.center),
                ),
                data: (check) {
                  final count = check.sites
                      .where(
                        (e) => statusOf(e) == BookmarkCheckStatus.bookmarked,
                      )
                      .length;

                  final liked = check.sites
                      .where((e) => e.like == LikeCheckStatus.liked)
                      .length;

                  return ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(t.title, style: theme.textTheme.titleLarge),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Text(
                          [
                            t.bookmarked_on(n: count),
                            if (liked > 0) t.liked_on(n: liked),
                          ].join('\n'),
                        ),
                      ),
                      for (final site in check.sites)
                        _SiteTile(check: site, status: statusOf(site)),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Text(
                          check.withoutMd5 ? t.without_md5 : t.note,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  );
                },
              ),
        ),
      ),
    );
  }
}

class _SiteTile extends ConsumerWidget {
  const _SiteTile({required this.check, required this.status});

  final SiteBookmarkCheck check;
  final BookmarkCheckStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.bookmark_check;
    final site = check.site;
    final post = check.post;

    return ListTile(
      leading: site != null
          ? ConfigAwareWebsiteLogo.fromConfig(site.auth)
          : const KurumiIcon(KurumiIcons.bookmark),
      title: Text(check.name),
      subtitle: Text(
        [
          switch (status) {
            BookmarkCheckStatus.bookmarked => t.bookmarked,
            BookmarkCheckStatus.notBookmarked => t.not_bookmarked,
            BookmarkCheckStatus.looking => t.looking,
            BookmarkCheckStatus.missing => t.missing,
            BookmarkCheckStatus.failed => t.failed,
          },
          // Until then the line above says that it's looking.
          if (status != BookmarkCheckStatus.looking)
            ?switch (check.like) {
              LikeCheckStatus.looking => t.checking_like,
              LikeCheckStatus.liked => t.liked,
              LikeCheckStatus.notLiked => t.not_liked,
              LikeCheckStatus.unknown => t.unknown_like,
              null => null,
            },
        ].join('\n'),
      ),
      trailing: switch (status) {
        BookmarkCheckStatus.bookmarked => KurumiIcon(
          KurumiIcons.bookmark,
          filled: true,
          color: Theme.of(context).colorScheme.primary,
        ),
        BookmarkCheckStatus.looking => const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        BookmarkCheckStatus.notBookmarked when site != null && post != null =>
          OutlinedButton(
            onPressed: () =>
                unawaited(ref.read(syncSiteProvider(site)).bookmark(post)),
            child: Text(t.add),
          ),
        _ => null,
      },
    );
  }
}
