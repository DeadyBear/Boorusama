// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../config_widgets/website_logo.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import '../providers/liked_posts.dart';
import '../providers/likes_import.dart';

/// The sites whose likes are kept on the device, with a button to import them.
class RememberedLikesCard extends ConsumerWidget {
  const RememberedLikesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.remembered_likes;
    final theme = Theme.of(context);
    // Profiles can share an account.
    final sites = {
      for (final site in ref.watch(booruConfigProvider).toList().reversed)
        ?likesAccountOf(site.auth): site,
    };
    if (sites.isEmpty) return const SizedBox.shrink();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(t.title, style: theme.textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(t.description, style: theme.textTheme.bodySmall),
            ),
            for (final MapEntry(key: account, value: site) in sites.entries)
              _SiteTile(account: account, site: site),
          ],
        ),
      ),
    );
  }
}

class _SiteTile extends ConsumerWidget {
  const _SiteTile({required this.account, required this.site});

  final String account;
  final BooruConfig site;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.remembered_likes;
    final liked = ref.watch(likedPostsProvider(account));
    final progress = ref.watch(likesImportProvider(site.id));
    final notifier = ref.watch(likesImportProvider(site.id).notifier);
    final checkedAt = liked.checkedAt;

    return ListTile(
      leading: ConfigAwareWebsiteLogo.fromConfig(site.auth),
      title: Text(site.name),
      subtitle: Text(
        [
          if (progress.running)
            t.reading(n: progress.read)
          else ...[
            t.count(n: liked.ids.length),
            if (!liked.complete)
              t.incomplete
            else if (checkedAt != null)
              t.imported(
                time: checkedAt.fuzzify(
                  locale: Localizations.localeOf(context),
                ),
              ),
            if (progress.failed) t.failed,
          ],
        ].join('\n'),
      ),
      trailing: OutlinedButton(
        onPressed: progress.running
            ? notifier.stop
            : () => unawaited(notifier.start()),
        child: Text(switch (progress) {
          (running: true, read: _, failed: _) => t.stop,
          _ when liked.complete => t.again,
          _ => t.import,
        }),
      ),
    );
  }
}
