// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/types.dart';
import '../../search/local/types.dart';
import 'feed_kind.dart';
import 'followed_artists.dart';
import 'following_session.dart';

const _kMaxArtists = 5;
const _kMaxTags = 8;

/// Followed artists and tags of the loaded posts that fit what is typed.
class FollowingSuggestions extends ConsumerWidget {
  const FollowingSuggestions({
    required this.controller,
    required this.kind,
    required this.artists,
    required this.posts,
    required this.onArtist,
    required this.onTag,
    super.key,
  });

  final TextEditingController controller;
  final FeedKind kind;
  final List<FollowedArtist> artists;
  final Iterable<MultiSearchPost> posts;
  final ValueChanged<FollowedArtist> onArtist;
  final ValueChanged<String> onTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String nameOf(FollowedArtist artist) =>
        ref.read(feedMemberNameProvider((kind, artist.name)));
    final counts = <String, int>{};
    for (final post in posts) {
      for (final tag in FollowingSession.tagsOf(post)) {
        counts.update(tag, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final tags = counts.entries.sortedBy<num>((e) => -e.value);

    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) {
        final t = context.t.following.search;
        final typed = lastTagOf(value.text);
        final foundArtists = typed.isEmpty
            ? const <FollowedArtist>[]
            : artists
                  .where(
                    (e) => {...e.allNames, normalizeArtist(nameOf(e))}.any(
                      (name) => name.contains(typed),
                    ),
                  )
                  .take(_kMaxArtists)
                  .toList();
        final foundTags = typed.isEmpty
            ? const <MapEntry<String, int>>[]
            : tags
                  .where((e) => e.key.toLowerCase().contains(typed))
                  .take(_kMaxTags)
                  .toList();
        if (foundArtists.isEmpty && foundTags.isEmpty) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            child: Text(
              typed.isEmpty ? t.help : context.t.generic.no_content,
              style: TextStyle(
                color: Kurumi.themeOf(context).colorScheme.hintColor,
              ),
            ),
          );
        }

        return Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final artist in foundArtists)
                ListTile(
                  dense: true,
                  leading: const KurumiIcon(KurumiIcons.person),
                  title: Text(nameOf(artist)),
                  subtitle: Text(
                    switch (kind) {
                      FeedKind.artists => t.artist,
                      FeedKind.favorites =>
                        context.t.following.favorites.favorite,
                    },
                  ),
                  onTap: () => onArtist(artist),
                ),
              for (final MapEntry(key: tag, value: count) in foundTags)
                ListTile(
                  dense: true,
                  title: Text(tag),
                  trailing: Text('$count'),
                  onTap: () => onTag(tag),
                ),
            ],
          ),
        );
      },
    );
  }
}
