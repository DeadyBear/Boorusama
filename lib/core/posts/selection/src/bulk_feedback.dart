// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../router.dart';

final bulkFeedbackProvider = Provider<BulkFeedback>(BulkFeedback.new);

/// Messages of actions that can outlive the page they were started from.
class BulkFeedback {
  BulkFeedback(this._ref);

  final Ref _ref;

  BuildContext? get context =>
      _ref.read(appNavigationProvider).navigatorKey.currentContext;

  void show(
    String Function(Translations t) message, {
    VoidCallback? onUndo,
  }) {
    final context = this.context;
    if (context == null || !context.mounted) return;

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
            message(context.t),
            style: TextStyle(color: colors.onInverseSurface),
          ),
          action: onUndo != null
              ? SnackBarAction(
                  label: context.t.favorite_tags.undo,
                  textColor: colors.onInverseSurface,
                  onPressed: onUndo,
                )
              : null,
        ),
      );
  }
}
