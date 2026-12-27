// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../config_widgets/website_logo.dart';
import '../../../configs/config/types.dart';
import '../../../configs/manage/providers.dart';
import '../../../multi_search/types.dart';
import '../../../posts/post/types.dart';
import '../../../themes/theme/types.dart';
import '../providers/bookmarked_sites.dart';

const _kMaxLogos = 3;

/// Shown on an image of one site that is bookmarked on others.
class BookmarkedElsewhereMark extends ConsumerWidget {
  const BookmarkedElsewhereMark({
    required this.post,
    required this.auth,
    super.key,
  });

  final Post post;
  final BooruConfigAuth auth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final md5 = md5KeyOf(post);
    if (md5 == null || !ref.watch(markOtherBookmarksProvider)) {
      return const SizedBox.shrink();
    }

    final here = siteHostOf(auth.url);
    // As text, so other changes don't draw every image again.
    final hosts = ref.watch(
      bookmarkedSitesProvider.select(
        (sites) => (sites.valueOrNull?[md5] ?? const {})
            .where((host) => host != here)
            .join(' '),
      ),
    );
    if (hosts.isEmpty) return const SizedBox.shrink();

    final others = hosts.split(' ').toSet();
    final sites = {
      for (final site in ref.watch(booruConfigProvider))
        if (others.contains(siteHostOf(site.url))) siteHostOf(site.url): site,
    }.values.take(_kMaxLogos);

    return Semantics(
      label: context.t.bookmark_check.bookmarked_on(n: others.length),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.extendedColorScheme.surfaceContainerOverlayDim,
            borderRadius: const BorderRadius.all(Radius.circular(4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              KurumiIcon(
                KurumiIcons.bookmark,
                filled: true,
                size: 16,
                color: context.colors.upvoteColor,
              ),
              for (final site in sites)
                ConfigAwareWebsiteLogo.fromConfig(
                  site.auth,
                  width: 14,
                  height: 14,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class MarkOtherBookmarksTile extends ConsumerWidget {
  const MarkOtherBookmarksTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KurumiSwitchListTile(
    title: Text(context.t.bookmark_check.mark),
    subtitle: Text(context.t.bookmark_check.mark_description),
    value: ref.watch(markOtherBookmarksProvider),
    onChanged: (value) =>
        ref.read(markOtherBookmarksProvider.notifier).set(enabled: value),
  );
}
