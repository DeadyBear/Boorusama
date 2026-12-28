// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../cache/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../developer_options/providers.dart';
import '../../../../images/manual_loading.dart';
import '../../../post/providers.dart';
import '../../../post/types.dart';
import '../types/animated_posts_default_state.dart';
import '../types/grid_thumbnail_url_generator.dart';
import 'providers.dart';

const kOriginalThumbnailsKey = 'original_thumbnails';

/// Posts that are only scrolled past aren't worth a request.
const _kSettleDelay = Duration(milliseconds: 300);

/// Whether sites that only list small thumbnails show the originals instead.
final originalThumbnailsProvider =
    NotifierProvider<OriginalThumbnailsNotifier, bool>(
      OriginalThumbnailsNotifier.new,
    );

class OriginalThumbnailsNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kOriginalThumbnailsKey) != 'false';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref
        .read(miscDataStoreProvider)
        .put(kOriginalThumbnailsKey, '$enabled');
  }
}

/// The original image of a post that was listed with a small thumbnail only.
/// Null for other posts, for videos, and if it can't be loaded.
final _originalThumbnailProvider = FutureProvider.autoDispose
    .family<String?, (BooruConfigAuth, Post)>((ref, params) async {
      final (config, post) = params;
      var gone = false;
      final settled = Completer<void>();
      final timer = Timer(_kSettleDelay, settled.complete);
      ref.onDispose(() {
        gone = true;
        timer.cancel();
      });
      await settled.future;

      try {
        final full = await ref
            .read(postCompleterProvider)
            .completeInBackground(config, post, isCancelled: () => gone);

        return full == null || full.isVideo || full.originalImageUrl.isEmpty
            ? null
            : full.originalImageUrl;
      } catch (_) {
        // The thumbnail stays.
        return null;
      }
    });

extension OriginalThumbnailX on WidgetRef {
  /// [media] with the original image of [post], if its site only listed a small
  /// thumbnail and it's loaded by now.
  GridThumbnailMedia watchOriginalThumbnail(
    BooruConfigAuth config,
    Post post,
    GridThumbnailMedia media, {
    String? mediaKey,
  }) {
    if (!watch(postCompleterProvider).isPartial(config, post) ||
        !watch(originalThumbnailsProvider) ||
        !watch(automaticMediaLoadingEnabledProvider)) {
      return media;
    }
    if (watch(manualImageLoadingProvider)) {
      final key = mediaKey ?? thumbnailKeyOf(post);
      if (!watch(requestedMediaProvider.select((e) => e.contains(key)))) {
        return media;
      }
    }

    final url = watch(_originalThumbnailProvider((config, post))).valueOrNull;
    final isStill =
        watch(gridThumbnailSettingsProvider(config))
            .animatedPostsDefaultState ==
        AnimatedPostsDefaultState.static;
    if (url == null || (isStill && _isGif(url))) return media;

    return GridThumbnailMedia(
      url: url,
      aspectRatio: media.aspectRatio,
      placeholderUrl: media.url,
      isUpgraded: true,
    );
  }
}

bool _isGif(String url) =>
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.gif') ?? false;

class OriginalThumbnailsTile extends ConsumerWidget {
  const OriginalThumbnailsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KurumiSwitchListTile(
    title: Text(context.t.original_thumbnails.setting),
    subtitle: Text(context.t.original_thumbnails.setting_description),
    value: ref.watch(originalThumbnailsProvider),
    onChanged: (value) => unawaited(
      ref.read(originalThumbnailsProvider.notifier).set(enabled: value),
    ),
  );
}
