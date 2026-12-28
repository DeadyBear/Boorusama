// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import 'list_updater.dart';
import 'my_lists.dart';
import 'routes.dart';

/// Shows only posts from the user's lists in every listing, or all of them.
class MyListsButton extends ConsumerWidget {
  const MyListsButton({super.key});

  void _toggle(BuildContext context, WidgetRef ref, {required bool active}) {
    if (!active && ref.read(chosenListTagsProvider).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t.my_lists.nothing_chosen)),
      );
      goToMyListsPage(ref);
      return;
    }
    unawaited(
      ref.read(myListsFilterProvider.notifier).setEnabled(enabled: !active),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(myListsProvider.select((e) => e.lists.isEmpty))) {
      return const SizedBox.shrink();
    }

    // Updates lists of other sites once a day.
    ref.listen(listUpdaterProvider, (_, _) {});
    final t = context.t.my_lists;
    final selectionMode = SelectionMode.of(context);
    final active = ref.watch(wantedListTagsProvider.select((e) => e != null));
    final colors = Theme.of(context).colorScheme;
    final overlay = context.extendedColorScheme;

    return ListenableBuilder(
      listenable: selectionMode,
      builder: (context, child) => Visibility.maintain(
        visible: !selectionMode.isActive,
        child: child!,
      ),
      child: Semantics(
        label: active ? t.show_all : t.show_only,
        child: IconButton(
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
          onPressed: () => _toggle(context, ref, active: active),
          onLongPress: () => goToMyListsPage(ref),
          icon: const KurumiIcon(KurumiIcons.bulletedList),
        ),
      ),
    );
  }
}
