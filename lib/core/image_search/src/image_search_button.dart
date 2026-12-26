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
import 'image_query.dart';
import 'routes.dart';

class ImageSearchButton extends ConsumerWidget {
  const ImageSearchButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    splashRadius: 20,
    tooltip: context.t.image_search.title,
    icon: const KurumiIcon(KurumiIcons.imageSearch),
    onPressed: () => goToImageSearchPage(ref),
  );
}

ButtonData imageSearchButtonData(
  BuildContext context,
  WidgetRef ref, {
  required Post post,
  required BooruConfigAuth config,
}) => SimpleButtonData(
  icon: KurumiIcons.imageSearch.data,
  title: context.t.image_search.for_post,
  onPressed: () =>
      goToImageSearchPage(ref, source: PostImageSource(post, config)),
);

class ImageSearchContextMenuTile extends ConsumerWidget {
  const ImageSearchContextMenuTile({
    required this.post,
    this.config,
    super.key,
  });

  final Post post;

  /// The site of the post, the current one by default.
  final BooruConfigAuth? config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = config ?? ref.watchConfigAuth;

    return KurumiContextMenuTile(
      title: context.t.image_search.for_post,
      onTap: () =>
          goToImageSearchPage(ref, source: PostImageSource(post, auth)),
    );
  }
}
