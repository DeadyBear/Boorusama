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
import '../../../widgets/adaptive_button_row.dart';
import '../../post/types.dart';
import 'hidden_posts_notifier.dart';

ButtonData hidePostButtonData(
  BuildContext context,
  WidgetRef ref, {
  required Post post,
  required BooruConfigAuth config,
}) {
  final provider = hiddenPostsProvider(config.hiddenPostsSite);
  final hidden = ref.watch(provider.select((ids) => ids.contains(post.id)));

  return SimpleButtonData(
    icon: hidden
        ? KurumiIcons.visibleLegacy.data
        : KurumiIcons.hiddenLegacy.data,
    title: hidden ? context.t.post.action.unhide : context.t.post.action.hide,
    onPressed: () => toggleHiddenPost(
      context,
      ref.read(provider.notifier),
      postId: post.id,
      hidden: hidden,
    ),
  );
}

class HidePostContextMenuTile extends ConsumerWidget {
  const HidePostContextMenuTile({
    required this.post,
    required this.feedbackContext,
    super.key,
  });

  final Post post;

  /// The menu closes on tap, so feedback needs a context that outlives it.
  final BuildContext feedbackContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = hiddenPostsProvider(ref.watchConfigAuth.hiddenPostsSite);
    final hidden = ref.watch(provider.select((ids) => ids.contains(post.id)));
    final notifier = ref.watch(provider.notifier);

    return KurumiContextMenuTile(
      title: hidden ? context.t.post.action.unhide : context.t.post.action.hide,
      onTap: () => toggleHiddenPost(
        feedbackContext,
        notifier,
        postId: post.id,
        hidden: hidden,
      ),
    );
  }
}

void toggleHiddenPost(
  BuildContext context,
  HiddenPostsNotifier notifier, {
  required int postId,
  required bool hidden,
}) {
  if (hidden) {
    unawaited(notifier.unhide(postId));
    return;
  }

  if (context.mounted) {
    final colors = Theme.of(context).colorScheme;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(12, 4, 12, kToolbarHeight + 16),
          backgroundColor: colors.inverseSurface,
          content: Text(
            context.t.post.hidden,
            style: TextStyle(color: colors.onInverseSurface),
          ),
          action: SnackBarAction(
            label: context.t.favorite_tags.undo,
            textColor: colors.onInverseSurface,
            onPressed: () => unawaited(notifier.unhide(postId)),
          ),
        ),
      );
  }

  unawaited(notifier.hide(postId));
}
