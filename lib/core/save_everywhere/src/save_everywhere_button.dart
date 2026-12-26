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
import '../../posts/post/types.dart';
import '../../widgets/adaptive_button_row.dart';
import 'save_everywhere.dart';
import 'save_everywhere_feedback.dart';
import 'save_everywhere_settings.dart';
import 'save_everywhere_sheet.dart';

ButtonData saveEverywhereButtonData(
  BuildContext context, {
  required Post post,
  required BooruConfigAuth config,
}) => SimpleButtonData(
  icon: KurumiIcons.saveEverywhereLegacy.data,
  title: context.t.save_everywhere.title,
  onPressed: () => unawaited(saveEverywhere(context, post, config)),
);

class SaveEverywhereContextMenuTile extends ConsumerWidget {
  const SaveEverywhereContextMenuTile({
    required this.post,
    required this.feedbackContext,
    super.key,
  });

  final Post post;

  /// The menu closes on tap, so this has to outlive it.
  final BuildContext feedbackContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigAuth;

    return KurumiContextMenuTile(
      title: context.t.save_everywhere.title,
      onTap: () => unawaited(saveEverywhere(feedbackContext, post, config)),
    );
  }
}

/// Likes and bookmarks the post here and on the chosen sites. Asks for the
/// sites the first time.
Future<void> saveEverywhere(
  BuildContext context,
  Post post,
  BooruConfigAuth config,
) => saveAllEverywhere(context, [post], config);

Future<void> saveAllEverywhere(
  BuildContext context,
  List<Post> posts,
  BooruConfigAuth config,
) async {
  if (!context.mounted) return;

  final container = ProviderScope.containerOf(context, listen: false);
  final saver = container.read(saveEverywhereProvider);
  final feedback = container.read(saveEverywhereFeedbackProvider);

  if (container.read(saveEverywhereSettingsProvider) == null &&
      !await showSaveEverywhereSheet(context, canSave: true)) {
    return;
  }

  feedback
    ..showStarted()
    ..showOutcome(await saver.save(config, posts, includeSource: true));
}
