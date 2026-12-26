// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'multi_search_blacklists.dart';

Future<void> showMultiSearchBlacklistSheet(BuildContext context) =>
    Kurumi.showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const MultiSearchBlacklistSheet(),
    );

/// Picks the blacklists that apply to multi-search.
class MultiSearchBlacklistSheet extends ConsumerWidget {
  const MultiSearchBlacklistSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.multi_search.blacklists;
    final theme = Theme.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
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
                  t.description,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              for (final list in ref.watch(multiSearchBlacklistsProvider))
                _BlacklistTile(list: list),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlacklistTile extends ConsumerWidget {
  const _BlacklistTile({required this.list});

  final MultiSearchBlacklist list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.multi_search.blacklists;
    final tags = ref.watch(multiSearchBlacklistTagsProvider(list));

    final optional = switch (list) {
      HiddenArtistsBlacklist() || GlobalBlacklist() => false,
      AccountBlacklist() || ProfileBlacklist() => true,
    };
    // Most sites and profiles have no list of their own.
    if (optional && (tags.valueOrNull?.isEmpty ?? !tags.hasError)) {
      return const SizedBox.shrink();
    }

    return SwitchListTile(
      title: Text(switch (list) {
        HiddenArtistsBlacklist() => t.hidden_artists,
        GlobalBlacklist() => t.global,
        AccountBlacklist(:final site) => t.account(site: site.name),
        ProfileBlacklist(:final site) => t.profile(site: site.name),
      }),
      subtitle: switch (tags) {
        AsyncError() => Text(t.load_failed),
        AsyncValue(:final value?) => Text(t.count(n: value.length)),
        _ => null,
      },
      value: ref.watch(multiSearchBlacklistEnabledProvider(list)),
      onChanged: (value) => unawaited(
        ref
            .read(multiSearchBlacklistChoicesProvider.notifier)
            .set(list, enabled: value),
      ),
    );
  }
}
