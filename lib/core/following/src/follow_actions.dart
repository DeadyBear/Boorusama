// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../posts/hidden/widgets.dart';
import '../../posts/post/types.dart';
import '../../posts/selection/providers.dart';
import 'followed_artists.dart';
import 'following_settings.dart';

final followActionsProvider = Provider<FollowActions>(FollowActions.new);

/// Follows and unfollows artists, with feedback.
class FollowActions {
  const FollowActions(this._ref);

  final Ref _ref;

  FollowedArtistsNotifier get _notifier =>
      _ref.read(followedArtistsProvider.notifier);

  void follow(Set<String> artists) {
    unawaited(
      _notifier
          .follow(artists)
          .then((_) => _ref.read(artistNameResolverProvider).resolve()),
    );
    _ref
        .read(bulkFeedbackProvider)
        .show(
          (t) => t.following.followed(artist: artists.join(', ')),
          onUndo: () => unawaited(_notifier.unfollow(artists)),
        );
  }

  void unfollow(Set<String> artists) {
    final removed = [
      for (final artist in _ref.read(followedArtistsProvider))
        if (artist.allNames.any(artists.contains)) artist,
    ];
    unawaited(_notifier.unfollow(artists));
    _ref
        .read(bulkFeedbackProvider)
        .show(
          (t) => t.following.unfollowed(
            artist: removed.map((e) => e.name).join(', '),
          ),
          onUndo: () => unawaited(_notifier.addAll(removed)),
        );
  }
}

/// Follows the artist of a post.
class FollowArtistContextMenuTile extends ConsumerWidget {
  const FollowArtistContextMenuTile({
    required this.post,
    required this.feedbackContext,
    this.config,
    super.key,
  });

  final Post post;

  /// The menu closes on tap, so picking an artist needs a context that
  /// outlives it.
  final BuildContext feedbackContext;

  /// The site of the post, the current one by default.
  final BooruConfigAuth? config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = config ?? ref.watchConfigAuth;
    final actions = ref.watch(followActionsProvider);
    final followed = followedArtistsOf(post, ref.watch(followedNamesProvider));

    return KurumiContextMenuTile(
      title: followed.isEmpty
          ? context.t.following.follow
          : context.t.following.unfollow,
      onTap: () async {
        if (followed.isNotEmpty) {
          actions.unfollow(followed);
          return;
        }

        final artists = await pickArtistsOf(feedbackContext, post, auth);
        if (artists != null) actions.follow(artists);
      },
    );
  }
}

/// Follows the artist a tag stands for.
class FollowTagContextMenuTile extends ConsumerWidget {
  const FollowTagContextMenuTile({required this.tag, super.key});

  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = normalizeArtist(tag);
    final followed = ref.watch(followedNamesProvider).contains(name);
    final actions = ref.watch(followActionsProvider);

    return KurumiContextMenuTile(
      title: followed
          ? context.t.following.unfollow
          : context.t.following.follow,
      onTap: () => followed ? actions.unfollow({name}) : actions.follow({name}),
    );
  }
}
