// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../image_search/routes.dart';
import 'multi_search_blacklist_sheet.dart';
import 'multi_search_session.dart';
import 'multi_search_sites.dart';
import 'multi_search_thumbnail_actions.dart';

class MultiSearchSiteChips extends ConsumerWidget {
  const MultiSearchSiteChips({
    required this.session,
    required this.onTranslationTap,
    super.key,
  });

  final MultiSearchSession? session;
  final VoidCallback onTranslationTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(booruConfigProvider);
    final selected = {
      for (final site in ref.watch(multiSearchSitesProvider)) site.id,
    };

    Widget chips(Map<int, MultiSearchSiteStatus> statuses) => ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ActionChip(
            avatar: const KurumiIcon(KurumiIcons.blacklist),
            label: Text(context.t.multi_search.blacklists.title),
            onPressed: () => unawaited(showMultiSearchBlacklistSheet(context)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ActionChip(
            avatar: const KurumiIcon(KurumiIcons.imageSearch),
            label: Text(context.t.image_search.short_title),
            onPressed: () => goToImageSearchPage(ref),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ActionChip(
            avatar: const KurumiIcon(KurumiIcons.translate),
            label: Text(context.t.multi_search.translation.title),
            onPressed: onTranslationTap,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ActionChip(
            avatar: const KurumiIcon(KurumiIcons.favorite),
            label: Text(context.t.multi_search.thumbnail_buttons.title),
            onPressed: () => unawaited(showMultiSearchThumbnailSheet(context)),
          ),
        ),
        for (final site in sites)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FilterChip(
              selected: selected.contains(site.id),
              tooltip: switch (statuses[site.id]) {
                MultiSearchSiteStatus.failed =>
                  context.t.multi_search.failed_on(sites: site.name),
                _ => null,
              },
              avatar: switch (statuses[site.id]) {
                MultiSearchSiteStatus.loading => const Padding(
                  padding: EdgeInsets.all(4),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                MultiSearchSiteStatus.failed => KurumiIcon(
                  KurumiIcons.warning,
                  color: Theme.of(context).colorScheme.error,
                ),
                _ => ConfigAwareWebsiteLogo.fromConfig(site.auth),
              },
              showCheckmark: false,
              label: Text(site.name),
              onSelected: (_) => unawaited(
                ref.read(multiSearchSitesProvider.notifier).toggle(site),
              ),
            ),
          ),
      ],
    );

    return SizedBox(
      height: 48,
      child: switch (session) {
        null => chips(const {}),
        final session => ValueListenableBuilder(
          valueListenable: session.statuses,
          builder: (context, statuses, _) => chips({
            for (final MapEntry(:key, :value) in statuses.entries)
              if (selected.contains(key)) key: value,
          }),
        ),
      },
    );
  }
}
