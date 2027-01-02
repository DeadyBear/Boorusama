// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import 'favorite_widgets.dart';
import 'list_favorites.dart';
import 'tag_picture.dart';

const kThumbnailViewKey = 'my_lists_thumbnails';
const kPictureTileWidth = 112.0;
const kPictureTileHeight = 204.0;

/// Whether characters and favorites are shown as large pictures.
final thumbnailViewProvider = NotifierProvider<ThumbnailViewNotifier, bool>(
  ThumbnailViewNotifier.new,
);

class ThumbnailViewNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kThumbnailViewKey) == 'true';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref.read(miscDataStoreProvider).put(kThumbnailViewKey, '$enabled');
  }
}

class ThumbnailViewButton extends ConsumerWidget {
  const ThumbnailViewButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;
    final enabled = ref.watch(thumbnailViewProvider);

    return IconButton(
      tooltip: enabled ? t.view_list : t.view_thumbnails,
      onPressed: () => unawaited(
        ref.read(thumbnailViewProvider.notifier).set(enabled: !enabled),
      ),
      icon: KurumiIcon(
        enabled ? KurumiIcons.bulletedList : KurumiIcons.image,
      ),
    );
  }
}

/// A title or character as a picture with its name, and a star to keep it.
class PictureTile extends StatelessWidget {
  const PictureTile({
    required this.kind,
    required this.favorite,
    required this.onTap,
    super.key,
  });

  final FavoriteKind kind;
  final ListFavorite favorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                switch (kind) {
                  FavoriteKind.titles => TagPicture.title(tag: favorite.tag),
                  FavoriteKind.characters => TagPicture.character(
                    tag: favorite.tag,
                  ),
                },
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: theme.colorScheme.surface.withValues(alpha: 0.7),
                    shape: const CircleBorder(),
                    child: FavoriteStarButton(
                      kind: kind,
                      favorite: favorite,
                      isCompact: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 36,
            child: Text(
              favorite.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
