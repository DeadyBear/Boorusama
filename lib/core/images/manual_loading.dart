// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../cache/providers.dart';
import '../developer_options/providers.dart';
import '../posts/post/types.dart';

const kManualImageLoadingKey = 'load_images_manually';

/// Placeholders smaller than this can't fit a button.
const _kMinButtonSize = 72.0;

/// Whether images and videos of posts only load when the user asks.
final manualImageLoadingProvider =
    NotifierProvider<ManualImageLoadingNotifier, bool>(
      ManualImageLoadingNotifier.new,
    );

class ManualImageLoadingNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kManualImageLoadingKey) == 'true';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref
        .read(miscDataStoreProvider)
        .put(kManualImageLoadingKey, '$enabled');
  }
}

/// Whether images can be fetched before they are looked at.
final mediaPreloadEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(automaticMediaLoadingEnabledProvider) &&
      !ref.watch(manualImageLoadingProvider),
);

/// What the user asked for since the app was opened.
final requestedMediaProvider =
    NotifierProvider<RequestedMediaNotifier, Set<String>>(
      RequestedMediaNotifier.new,
    );

class RequestedMediaNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void load(Iterable<String> keys) => state = {...state, ...keys};

  /// The full image or video, and with it the thumbnail.
  void loadPost(Post post) => load([fullKeyOf(post), thumbnailKeyOf(post)]);
}

String thumbnailKeyOf(Post post) => 'thumbnail ${_mediaIdOf(post)}';

String fullKeyOf(Post post) => 'full ${_mediaIdOf(post)}';

/// IDs repeat between sites, but links don't.
String _mediaIdOf(Post post) => switch (post) {
  Post(:final thumbnailImageUrl) when thumbnailImageUrl.isNotEmpty =>
    thumbnailImageUrl,
  Post(:final originalImageUrl) when originalImageUrl.isNotEmpty =>
    originalImageUrl,
  _ => '${post.id}',
};

/// Says what the images below it belong to. Without one, each image asks for
/// itself.
class MediaScope extends InheritedWidget {
  const MediaScope({
    required String this.mediaKey,
    required super.child,
    super.key,
  });

  /// For images that were asked for by opening them.
  const MediaScope.requested({required super.child, super.key})
    : mediaKey = null;

  /// Null if the images may always load.
  final String? mediaKey;

  static MediaScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaScope>();

  @override
  bool updateShouldNotify(MediaScope oldWidget) =>
      mediaKey != oldWidget.mediaKey;
}

/// Takes the place of an image that wasn't asked for.
class ManualLoadPlaceholder extends StatelessWidget {
  const ManualLoadPlaceholder({
    super.key,
    this.onLoad,
    this.aspectRatio,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.isVideo = false,
  });

  /// Null if loading is offered elsewhere, such as in a menu.
  final VoidCallback? onLoad;
  final double? aspectRatio;
  final BorderRadius borderRadius;
  final bool isVideo;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final t = context.t.manual_images;
    final icon = KurumiIcon(
      isVideo ? KurumiIcons.play : KurumiIcons.image,
      color: colors.onSurfaceVariant,
    );

    final content = ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: colors.surfaceContainerHighest,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final onLoad = this.onLoad;
            if (onLoad == null) return Center(child: icon);

            return constraints.biggest.shortestSide < _kMinButtonSize
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onLoad,
                    child: Center(child: FittedBox(child: icon)),
                  )
                : Center(
                    child: FilledButton.tonalIcon(
                      onPressed: onLoad,
                      icon: icon,
                      label: Text(isVideo ? t.load_video : t.load),
                    ),
                  );
          },
        ),
      ),
    );

    return switch (aspectRatio) {
      final ratio? => AspectRatio(aspectRatio: ratio, child: content),
      null => content,
    };
  }
}

/// Loads the thumbnail of a post.
class LoadImageContextMenuTile extends ConsumerWidget {
  const LoadImageContextMenuTile({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = thumbnailKeyOf(post);
    if (!ref.watch(manualImageLoadingProvider) ||
        ref.watch(requestedMediaProvider.select((e) => e.contains(key)))) {
      return const SizedBox.shrink();
    }

    return KurumiContextMenuTile(
      title: context.t.manual_images.load,
      onTap: () => ref.read(requestedMediaProvider.notifier).load([key]),
    );
  }
}

/// Loads the thumbnails of a listing.
class LoadAllImagesButton extends ConsumerWidget {
  const LoadAllImagesButton({required this.posts, super.key});

  final Iterable<Post> Function() posts;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(manualImageLoadingProvider)
      ? IconButton(
          tooltip: context.t.manual_images.load_all,
          visualDensity: VisualDensity.compact,
          onPressed: () => ref
              .read(requestedMediaProvider.notifier)
              .load(posts().map(thumbnailKeyOf)),
          icon: const KurumiIcon(KurumiIcons.image),
        )
      : const SizedBox.shrink();
}

class ManualImageLoadingTile extends ConsumerWidget {
  const ManualImageLoadingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KurumiSwitchListTile(
    title: Text(context.t.manual_images.setting),
    subtitle: Text(context.t.manual_images.setting_description),
    value: ref.watch(manualImageLoadingProvider),
    onChanged: (value) => unawaited(
      ref.read(manualImageLoadingProvider.notifier).set(enabled: value),
    ),
  );
}
