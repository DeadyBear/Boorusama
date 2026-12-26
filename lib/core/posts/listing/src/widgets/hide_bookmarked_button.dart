// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../../settings/providers.dart';
import '../types/bookmark_filter_type.dart';

/// Shows or hides bookmarked posts in every listing.
class HideBookmarkedButton extends ConsumerWidget {
  const HideBookmarkedButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectionMode = SelectionMode.of(context);
    final hidden = ref.watch(
      settingsProvider.select(
        (value) => value.bookmarkFilterType.shouldFilterBookmarks,
      ),
    );
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: selectionMode,
      builder: (context, child) => Visibility(
        visible: !selectionMode.isActive,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: child!,
      ),
      child: IconButton(
        tooltip: hidden
            ? context.t.posts.actions.show_bookmarked
            : context.t.posts.actions.hide_bookmarked,
        isSelected: hidden,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          backgroundColor: hidden
              ? colors.primary
              : context.extendedColorScheme.surfaceContainerOverlay,
          foregroundColor: hidden
              ? colors.onPrimary
              : context.extendedColorScheme.onSurfaceContainerOverlay,
        ),
        onPressed: () => unawaited(
          ref
              .read(settingsNotifierProvider.notifier)
              .updateWith(
                (s) => s.copyWith(
                  bookmarkFilterType: hidden
                      ? BookmarkFilterType.none
                      : BookmarkFilterType.hideAll,
                ),
              ),
        ),
        icon: KurumiIcon(
          hidden ? KurumiIcons.bookmarkRemove : KurumiIcons.bookmark,
          filled: !hidden,
        ),
      ),
    );
  }
}
