// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../following/providers.dart';
import '../../multi_search/routes.dart';
import 'bookmark_stats.dart';
import 'favorite_widgets.dart';
import 'list_favorites.dart';
import 'my_lists.dart';
import 'tag_picture.dart';

/// The characters, titles and artists the user bookmarks most.
class BookmarkStatsPage extends ConsumerWidget {
  const BookmarkStatsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists.stats;
    final stats = ref.watch(bookmarkStatsProvider);

    return DefaultTabController(
      length: StatKind.values.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t.title),
          bottom: TabBar(
            tabAlignment: TabAlignment.fill,
            tabs: [
              for (final kind in StatKind.values)
                Tab(
                  text: switch (kind) {
                    StatKind.characters => t.characters,
                    StatKind.titles => t.titles,
                    StatKind.artists => t.artists,
                  },
                ),
            ],
          ),
        ),
        body: stats.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _Message(t.failed),
          data: (data) => Column(
            children: [
              if (!data.done) const LinearProgressIndicator(),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final kind in StatKind.values)
                      _StatList(kind: kind, stats: data),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatList extends ConsumerWidget {
  const _StatList({required this.kind, required this.stats});

  final StatKind kind;
  final BookmarkStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists.stats;
    final tags = stats.tags[kind]!;
    final more = stats.done && stats.hasMore
        ? Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: OutlinedButton(
                onPressed: ref.watch(statsPagerProvider).loadMore,
                child: Text(t.more),
              ),
            ),
          )
        : null;

    if (tags.isEmpty) {
      return _Message(
        !stats.done
            ? t.looking
            : stats.incomplete
            ? t.failed
            : t.none,
        action: more,
      );
    }

    return ListView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 16,
      ),
      children: [
        if (stats.incomplete)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              t.incomplete,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (final (index, stat) in tags.indexed)
          _StatTile(
            key: ValueKey(stat.tag),
            kind: kind,
            rank: index + 1,
            stat: stat,
          ),
        ?more,
      ],
    );
  }
}

class _StatTile extends ConsumerWidget {
  const _StatTile({
    required this.kind,
    required this.rank,
    required this.stat,
    super.key,
  });

  final StatKind kind;
  final int rank;
  final TagStat stat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tag = stat.tag;
    final favorite = switch (kind) {
      StatKind.titles => ListFavorite.ofTitleTag(
        tag,
        ref.watch(myListsProvider),
      ),
      _ => ListFavorite.character(tag),
    };

    return ListTile(
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          SizedBox(
            width: 24,
            child: Text('$rank', textAlign: TextAlign.center),
          ),
          switch (kind) {
            StatKind.characters => TagPicture.character(tag: tag, size: 48),
            StatKind.titles => TagPicture.title(tag: tag, size: 48),
            // Posts of an artist don't show the artist.
            StatKind.artists => const SizedBox.shrink(),
          },
        ],
      ),
      title: Text(favorite.name),
      subtitle: Text(
        context.t.following.suggestions.bookmarks(n: stat.count),
      ),
      trailing: switch (kind) {
        StatKind.characters => FavoriteStarButton(
          kind: FavoriteKind.characters,
          favorite: favorite,
        ),
        StatKind.titles => FavoriteStarButton(
          kind: FavoriteKind.titles,
          favorite: favorite,
        ),
        StatKind.artists => _FollowButton(artist: tag),
      },
      onTap: () => goToMultiSearchPage(ref, query: tag),
    );
  }
}

class _FollowButton extends ConsumerWidget {
  const _FollowButton({required this.artist});

  final String artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.following;
    final isFollowed = ref.watch(followedNamesProvider).contains(artist);
    final notifier = ref.watch(followedArtistsProvider.notifier);
    final resolver = ref.watch(artistNameResolverProvider);

    return isFollowed
        ? OutlinedButton(
            onPressed: () => unawaited(notifier.unfollow({artist})),
            child: Text(t.unfollow_short),
          )
        : FilledButton(
            onPressed: () => unawaited(
              notifier.follow({artist}).then((_) => resolver.resolve()),
            ),
            child: Text(t.follow_short),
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
        children: [
          Text(text, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}
