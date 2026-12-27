// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/routes.dart';
import 'artist_suggestions.dart';
import 'followed_artists.dart';
import 'following_settings.dart';

/// Artists to follow, picked from the bookmarks.
class SuggestedArtistsPage extends ConsumerWidget {
  const SuggestedArtistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.following.suggestions;
    final suggestions = ref.watch(artistSuggestionsProvider);
    final dismissed = ref.watch(dismissedArtistsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: suggestions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => _Message(t.failed),
        data: (data) {
          final artists = [
            for (final artist in data.artists)
              if (!dismissed.contains(artist.name)) artist,
          ];
          if (artists.isEmpty && data.done) {
            return _Message(
              data.incomplete ? t.failed : t.empty,
              action: data.hasMore ? _MoreButton(data: data) : null,
            );
          }

          return ListView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            children: [
              if (!data.done) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(
                  [t.description, if (data.incomplete) t.incomplete].join(' '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final artist in artists)
                _ArtistTile(key: ValueKey(artist.name), artist: artist),
              if (artists.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: data.done && !data.hasMore
                        ? Text(
                            t.end,
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        : _MoreButton(data: data),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MoreButton extends ConsumerWidget {
  const _MoreButton({required this.data});

  final ArtistSuggestions data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.following.suggestions;
    final pager = ref.watch(suggestionPagerProvider);

    return OutlinedButton(
      onPressed: data.done ? pager.loadMore : null,
      child: Text(data.done ? t.load_more : t.loading),
    );
  }
}

class _ArtistTile extends ConsumerWidget {
  const _ArtistTile({required this.artist, super.key});

  final ArtistSuggestion artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.following;
    final name = artist.name;
    final followed = ref.watch(followedNamesProvider).contains(name);
    final notifier = ref.watch(followedArtistsProvider.notifier);
    final resolver = ref.watch(artistNameResolverProvider);

    return ListTile(
      title: Text(name.replaceAll('_', ' ')),
      subtitle: Text(t.suggestions.bookmarks(n: artist.bookmarks)),
      // To see what the artist draws.
      onTap: () => goToMultiSearchPage(ref, query: name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (followed)
            OutlinedButton(
              onPressed: () => unawaited(notifier.unfollow({name})),
              child: Text(t.unfollow_short),
            )
          else ...[
            FilledButton(
              onPressed: () => unawaited(
                notifier.follow({name}).then((_) => resolver.resolve()),
              ),
              child: Text(t.follow_short),
            ),
            IconButton(
              tooltip: t.suggestions.dismiss,
              onPressed: () => unawaited(
                ref.read(dismissedArtistsProvider.notifier).add(name),
              ),
              icon: const KurumiIcon(KurumiIcons.close),
            ),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(text, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}
