// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../router.dart';
import '../../../widgets/adaptive_button_row.dart';
import '../../post/types.dart';
import 'hidden_artists_notifier.dart';

ButtonData hideArtistButtonData(
  BuildContext context,
  WidgetRef ref, {
  required Post post,
  required BooruConfigAuth config,
}) {
  final hidden = ref.watch(hiddenArtistsProvider).of(post).isNotEmpty;

  return SimpleButtonData(
    icon: hidden
        ? KurumiIcons.showArtistLegacy.data
        : KurumiIcons.hideArtistLegacy.data,
    title: hidden
        ? context.t.post.action.unhide_artist
        : context.t.post.action.hide_artist,
    onPressed: () => unawaited(toggleHiddenArtist(context, post, config)),
  );
}

class HideArtistContextMenuTile extends ConsumerWidget {
  const HideArtistContextMenuTile({
    required this.post,
    required this.feedbackContext,
    this.config,
    super.key,
  });

  final Post post;

  /// The menu closes on tap, so feedback needs a context that outlives it.
  final BuildContext feedbackContext;

  /// The site of the post, the current one by default.
  final BooruConfigAuth? config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = config ?? ref.watchConfigAuth;
    final hidden = ref.watch(hiddenArtistsProvider).of(post).isNotEmpty;

    return KurumiContextMenuTile(
      title: hidden
          ? context.t.post.action.unhide_artist
          : context.t.post.action.hide_artist,
      onTap: () => unawaited(toggleHiddenArtist(feedbackContext, post, auth)),
    );
  }
}

/// The artists of [post], picked by the user if there are several. Null if
/// there are none, which the user is told.
Future<Set<String>?> pickArtistsOf(
  BuildContext context,
  Post post,
  BooruConfigAuth auth,
) async {
  if (!context.mounted) return null;

  // The post may scroll away while the artist is looked up.
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = container.read(appNavigationProvider).navigatorKey;
  final t = context.t;

  void showError(String message) {
    final context = navigator.currentContext;
    if (context != null && context.mounted) {
      Kurumi.showErrorToast(context, message);
    }
  }

  final Set<String> artists;
  try {
    artists = await container.read(artistFinderProvider).find(post, auth);
  } catch (_) {
    showError(t.post.artist_lookup_failed);
    return null;
  }
  if (artists.isEmpty) {
    showError(t.post.no_artist);
    return null;
  }

  if (artists.length == 1) return artists;

  final navigatorContext = navigator.currentContext;
  if (navigatorContext == null || !navigatorContext.mounted) return null;

  return showDialog<Set<String>>(
    context: navigatorContext,
    builder: (context) => _ArtistPicker(artists: artists),
  );
}

/// Hides all posts by the post's artist, or shows them again.
Future<void> toggleHiddenArtist(
  BuildContext context,
  Post post,
  BooruConfigAuth auth,
) async {
  if (!context.mounted) return;

  // The post may scroll away while the artist is looked up.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = container.read(appNavigationProvider).navigatorKey;
  final colors = Theme.of(context).colorScheme;
  final t = context.t;
  final notifier = container.read(hiddenArtistNamesProvider.notifier);

  void showError(String message) {
    final context = navigator.currentContext;
    if (context != null && context.mounted) {
      Kurumi.showErrorToast(context, message);
    }
  }

  final hidden = container.read(hiddenArtistsProvider).of(post);
  if (hidden.isNotEmpty) {
    await notifier.unhide(hidden);
    return;
  }

  final chosen = await pickArtistsOf(context, post, auth);
  if (chosen == null) return;

  if (!await notifier.hide(chosen)) {
    showError(t.post.artist_not_hidden);
    return;
  }
  if (messenger == null || !messenger.mounted) return;

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 4, 12, kToolbarHeight + 16),
        backgroundColor: colors.inverseSurface,
        content: Text(
          t.post.artist_hidden(artist: chosen.join(', ')),
          style: TextStyle(color: colors.onInverseSurface),
        ),
        action: SnackBarAction(
          label: t.favorite_tags.undo,
          textColor: colors.onInverseSurface,
          onPressed: () => unawaited(notifier.unhide(chosen)),
        ),
      ),
    );
}

class _ArtistPicker extends StatelessWidget {
  const _ArtistPicker({required this.artists});

  final Set<String> artists;

  @override
  Widget build(BuildContext context) => SimpleDialog(
    title: Text(context.t.post.choose_artist),
    children: [
      for (final artist in artists)
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop({artist}),
          child: Text(artist),
        ),
      SimpleDialogOption(
        onPressed: () => Navigator.of(context).pop(artists),
        child: Text(context.t.post.all_artists),
      ),
    ],
  );
}
