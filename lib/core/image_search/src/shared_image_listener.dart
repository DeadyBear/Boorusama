// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_handler/share_handler.dart';

// Project imports:
import '../../../foundation/platform.dart';
import 'image_query.dart';
import 'routes.dart';

/// Images and videos shared from other apps. Not just their paths, as the same one can be
/// shared twice. Replaced in tests.
final sharedImagesProvider = StreamProvider<FileImageSource>((ref) async* {
  if (!ref.watch(appPlatformProvider).isAndroid) return;

  final cache = '${(await getTemporaryDirectory()).path}/';
  FileImageSource? imageOf(SharedMedia? media) =>
      switch (media?.attachments?.nonNulls.firstWhereOrNull(
        (e) =>
            e.type == SharedAttachmentType.image ||
            e.type == SharedAttachmentType.video,
      )) {
        // The plugin mostly copies the file to the cache, but not always.
        SharedAttachment(:final path) => FileImageSource(
          path,
          isCopy: path.startsWith(cache),
        ),
        null => null,
      };

  final handler = ShareHandler.instance;
  // Images shared while the first one is read would be missed otherwise.
  final later = StreamController<SharedMedia>();
  final subscription = handler.sharedMediaStream.listen(later.add);
  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(later.close());
  });

  if (imageOf(await handler.getInitialSharedMedia()) case final image?) {
    // Kept by the plugin, so it would be searched again.
    await handler.resetInitialSharedMedia();
    yield image;
  }

  await for (final media in later.stream) {
    if (imageOf(media) case final image?) yield image;
  }
});

/// Searches for images and videos shared to the app.
class SharedImageListener extends ConsumerWidget {
  const SharedImageListener({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(sharedImagesProvider, (_, next) {
      final image = next.valueOrNull;
      if (image == null || next.isLoading) return;

      // The router isn't ready before the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        goToImageSearchPage(ref, source: image);
      });
    });

    return child;
  }
}
