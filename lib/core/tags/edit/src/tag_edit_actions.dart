// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../posts/post/types.dart';
import '../../../widgets/adaptive_button_row.dart';
import 'providers.dart';
import 'routes.dart';

/// Null for sites whose tags can't be edited.
ButtonData? tagEditButtonData(
  BuildContext context,
  WidgetRef ref, {
  required Post post,
  required BooruConfigAuth config,
}) => ref.watch(tagEditorProvider(config)) == null
    ? null
    : SimpleButtonData(
        icon: KurumiIcons.edit.data,
        title: context.t.tag_edit.entry,
        onPressed: () => goToSiteTagEditPage(ref, config, post),
      );

class TagEditContextMenuTile extends ConsumerWidget {
  const TagEditContextMenuTile({
    required this.post,
    this.config,
    this.siteName,
    super.key,
  });

  final Post post;

  /// The site of the post, the current one by default.
  final BooruConfigAuth? config;

  /// Shown where a menu covers several sites.
  final String? siteName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = config ?? ref.watchConfigAuth;
    if (ref.watch(tagEditorProvider(auth)) == null) {
      return const SizedBox.shrink();
    }

    final t = context.t.tag_edit;

    return KurumiContextMenuTile(
      title: switch (siteName) {
        final site? => t.entry_on(site: site),
        null => t.entry,
      },
      onTap: () => goToSiteTagEditPage(ref, auth, post),
    );
  }
}
