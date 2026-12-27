// Dart imports:
import 'dart:async';

// Package imports:
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../post/types.dart';
import 'post_grid_controller.dart';

/// Swaps the listing for the posts that the blacklist hides from it.
class OnlyBlacklistedButton<T extends Post> extends StatelessWidget {
  const OnlyBlacklistedButton({required this.controller, super.key});

  final PostGridController<T> controller;

  @override
  Widget build(BuildContext context) {
    final selectionMode = SelectionMode.of(context);
    final colors = Theme.of(context).colorScheme;
    final overlay = context.extendedColorScheme;
    final t = context.t.posts.actions;

    return ListenableBuilder(
      listenable: Listenable.merge([
        selectionMode,
        controller.onlyBlacklisted,
        controller.tagCounts,
      ]),
      builder: (context, _) {
        final active = controller.onlyBlacklisted.value;
        final hasBlacklisted = controller.tagCounts.value.entries.any(
          (e) => e.key != kHiddenPostsFilter && e.value.isNotEmpty,
        );
        // Stays while it's on, so there is a way back.
        if (!active && !hasBlacklisted) {
          return const SizedBox.shrink();
        }

        return Visibility.maintain(
          visible: !selectionMode.isActive,
          child: IconButton(
            tooltip: active ? t.show_normal : t.only_blacklisted,
            isSelected: active,
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: active
                  ? colors.primary
                  : overlay.surfaceContainerOverlay,
              foregroundColor: active
                  ? colors.onPrimary
                  : overlay.onSurfaceContainerOverlay,
            ),
            onPressed: () => unawaited(
              controller.setOnlyBlacklisted(enabled: !active),
            ),
            icon: const KurumiIcon(KurumiIcons.blacklist),
          ),
        );
      },
    );
  }
}
