// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'routes.dart';
import 'upstream_updates_notifier.dart';

/// Shows up when the original project has changes the user hasn't seen.
class UpstreamUpdatesButton extends ConsumerWidget {
  const UpstreamUpdatesButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(upstreamCommitProvider) == null ||
        !ref.watch(upstreamUpdatesProvider.select((e) => e.hasUnseen))) {
      return const SizedBox.shrink();
    }

    return IconButton(
      tooltip: context.t.upstream_updates.title,
      onPressed: () => goToUpstreamUpdatesPage(ref),
      icon: const Badge(
        child: KurumiIcon(KurumiIcons.arrowUp),
      ),
    );
  }
}
