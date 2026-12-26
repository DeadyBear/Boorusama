// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../router.dart';
import 'save_everywhere.dart';
import 'save_everywhere_sheet.dart';

final saveEverywhereFeedbackProvider = Provider<SaveEverywhereFeedback>(
  SaveEverywhereFeedback.new,
);

/// Shows messages on the current page, since saving can outlive the one it was
/// started from.
class SaveEverywhereFeedback {
  const SaveEverywhereFeedback(this._ref);

  final Ref _ref;

  BuildContext? get context {
    final context = _ref
        .read(appNavigationProvider)
        .navigatorKey
        .currentContext;

    return context != null && context.mounted ? context : null;
  }

  void showStarted() {
    final context = this.context;
    if (context == null) return;
    _show(context, context.t.save_everywhere.saving);
  }

  void showOutcome(SaveEverywhereOutcome outcome) {
    final context = this.context;
    if (context == null) return;

    final t = context.t.save_everywhere;
    String? names(bool Function(SiteSave save) test) => switch ([
      for (final e in outcome.sites)
        if (test(e)) e.site.name,
    ]) {
      [] => null,
      final names => names.join(', '),
    };
    SiteSaveStatus statusOf(SiteSave e) => e.status;

    _show(
      context,
      [
        if (names(
              (e) =>
                  statusOf(e) == SiteSaveStatus.saved ||
                  statusOf(e) == SiteSaveStatus.unchanged,
            )
            case final sites?)
          t.saved(sites: sites),
        if (names((e) => statusOf(e) == SiteSaveStatus.missing)
            case final sites?)
          t.missing(sites: sites),
        if (names((e) => statusOf(e) == SiteSaveStatus.failed)
            case final sites?)
          t.failed(sites: sites),
        if (names((e) => e.cannotLike) case final sites?)
          t.cannot_like(sites: sites),
        if (outcome.withoutMd5) t.without_md5,
      ].join('\n'),
      action: t.options,
    );
  }

  void _show(BuildContext context, String message, {String? action}) {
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
            message,
            style: TextStyle(color: colors.onInverseSurface),
          ),
          action: action != null
              ? SnackBarAction(
                  label: action,
                  textColor: colors.onInverseSurface,
                  onPressed: () {
                    if (this.context case final context?) {
                      showSaveEverywhereSheet(context);
                    }
                  },
                )
              : null,
        ),
      );
  }
}
