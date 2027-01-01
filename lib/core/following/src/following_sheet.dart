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
import '../../multi_search/types.dart';
import '../../search/search/routes.dart';
import 'feed_kind.dart';
import 'follow_actions.dart';
import 'followed_artists.dart';
import 'following_settings.dart';

Future<void> showFollowingSheet(
  BuildContext context, {
  FeedKind kind = FeedKind.artists,
}) => Kurumi.showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => FollowingSheet(kind: kind),
);

/// The followed artists, and the sites their posts come from.
class FollowingSheet extends ConsumerWidget {
  const FollowingSheet({this.kind = FeedKind.artists, super.key});

  final FeedKind kind;

  void _add(BuildContext context, WidgetRef ref) {
    void follow(String tag) {
      final name = normalizeArtist(tag);
      if (name.isNotEmpty) ref.read(followActionsProvider).follow({name});
    }

    goToQuickSearchPage(
      context,
      ref: ref,
      initialConfig: ref.read(followingSitesProvider).firstOrNull?.auth,
      showInputSelector: false,
      onSelected: (tag, _) => follow(tag),
      onSubmitted: (context, text, _) {
        Navigator.of(context).pop();
        follow(text);
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.following;
    final theme = Theme.of(context);
    final artists = ref.watch(followedArtistsProvider);
    final selected = {
      for (final site in ref.watch(followingSitesProvider)) site.id,
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(t.sites, style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  t.sites_description,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              for (final site in ref.watch(booruConfigProvider))
                CheckboxListTile(
                  secondary: ConfigAwareWebsiteLogo.fromConfig(site.auth),
                  title: Text(site.name),
                  subtitle: switch (SearchDialect.of(site.auth.booruType)) {
                    SearchDialect.gelbooru || SearchDialect.gelbooruV2 => null,
                    _ => Text(t.slow_site),
                  },
                  value: selected.contains(site.id),
                  onChanged: (value) => unawaited(
                    ref
                        .read(followingSettingsProvider.notifier)
                        .setSite(site, enabled: value ?? false),
                  ),
                ),
              // Favorites are chosen with their stars.
              if (kind == FeedKind.artists) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    t.artists(n: artists.length),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                ListTile(
                  leading: const KurumiIcon(KurumiIcons.add),
                  title: Text(t.add),
                  onTap: () => _add(context, ref),
                ),
                for (final artist in artists)
                  ListTile(
                    title: Text(artist.name.replaceAll('_', ' ')),
                    trailing: TextButton(
                      onPressed: () => unawaited(
                        ref.read(followedArtistsProvider.notifier).unfollow({
                          artist.name,
                        }),
                      ),
                      child: Text(t.unfollow_short),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
