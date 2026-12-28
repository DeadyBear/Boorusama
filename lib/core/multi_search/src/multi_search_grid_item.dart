// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../images/manual_loading.dart';
import '../../bookmarks/providers.dart';
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../images/booru_image.dart';
import '../../posts/listing/providers.dart';
import '../../posts/listing/types.dart';
import '../../posts/listing/widgets.dart';
import '../../posts/post/providers.dart';
import '../../posts/post/widgets.dart';
import '../../settings/providers.dart';
import '../../themes/theme/types.dart';
import 'multi_search_post.dart';
import 'multi_search_post_actions.dart';
import 'multi_search_thumbnail_actions.dart';
import 'routes.dart';

class MultiSearchGridItem extends ConsumerWidget {
  const MultiSearchGridItem({
    required this.index,
    required this.controller,
    required this.scrollController,
    super.key,
  });

  final int index;
  final PostGridController<MultiSearchPost> controller;
  final AutoScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = controller.posts[index];
    final auth = post.primary.site.auth;
    // Another site may have listed a better image.
    final completer = ref.watch(postCompleterProvider);
    final shown = [post.primary, ...post.copies.all].firstWhere(
      (copy) => !completer.isPartial(copy.site.auth, copy.post),
      orElse: () => post.primary,
    );
    final imageAuth = shown.site.auth;
    final media = ref.watchOriginalThumbnail(
      imageAuth,
      shown.post,
      ref
          .watch(gridThumbnailUrlGeneratorProvider(imageAuth))
          .resolve(
            shown.post,
            settings: ref.watch(gridThumbnailSettingsProvider(imageAuth)),
          ),
      mediaKey: thumbnailKeyOf(post),
    );
    final (radius, listType) = ref.watch(
      imageListingSettingsProvider.select(
        (value) => (value.imageBorderRadius, value.imageListType),
      ),
    );

    final selection = SelectionMode.of(context);

    return MultiSearchPostContextMenu(
      post: post,
      index: index,
      posts: () => controller.posts,
      child: ExplicitContentBlockOverlay(
        rating: post.rating,
        child: ListenableBuilder(
          listenable: selection,
          builder: (context, _) => DefaultSelectableItem(
            index: index,
            post: post,
            config: auth,
            indicatorSize: ref.watch(selectionIndicatorSizeProvider),
            item: ImageGridItem(
              borderRadius: BorderRadius.circular(radius),
              isGif: post.isGif,
              isAI: post.isAI,
              isAnimated: post.isAnimated,
              hasSound: post.hasSound,
              duration: post.duration,
              autoScrollOptions: AutoScrollOptions(
                controller: scrollController,
                index: index,
              ),
              hideOverlay: selection.isActive,
              splashColor: selection.isActive ? Colors.transparent : null,
              onTap: selection.isActive
                  ? () => selection.toggleItem(index)
                  : () => goToMultiSearchDetailsPage(
                      ref,
                      controller: controller,
                      index: index,
                      thumbnailUrl: media.url,
                    ),
              leadingIcons: [_SiteBadges(post: post)],
              quickActionButton: MultiSearchThumbnailButtons(post: post),
              image: MediaScope(
                mediaKey: thumbnailKeyOf(post),
                child: BooruImage(
                  config: imageAuth,
                  aspectRatio: media.aspectRatio,
                  imageUrl: media.url,
                  borderRadius: BorderRadius.circular(radius),
                  forceCover: listType == ImageListType.standard,
                  fit: listType == ImageListType.classic
                      ? BoxFit.contain
                      : null,
                  placeholderUrl: media.placeholderUrl,
                  placeholderAspectRatio: media.placeholderAspectRatio,
                  placeholderFit: media.placeholderFit,
                  forceLoadPlaceholder: media.isUpgraded,
                  decodeAtLayoutSize: media.isUpgraded,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows which sites have the image, and whether it's liked or bookmarked.
class _SiteBadges extends StatelessWidget {
  const _SiteBadges({required this.post});

  final MultiSearchPost post;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: post.copies,
    builder: (context, _) => Consumer(
      builder: (context, ref, _) {
        final marks = ref.watchMarks(post);
        // On a site that isn't among the results.
        final md5 = md5KeyOf(post);
        final bookmarkedElsewhere =
            !marks.bookmarked &&
            md5 != null &&
            ref.watch(markOtherBookmarksProvider) &&
            ref.watch(
              bookmarkedSitesProvider.select(
                (sites) => sites.valueOrNull?.containsKey(md5) ?? false,
              ),
            );
        final sites = {
          for (final copy in post.copies.all) copy.site.url: copy.site,
        }.values;

        return IgnorePointer(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: context.extendedColorScheme.surfaceContainerOverlayDim,
              borderRadius: const BorderRadius.all(Radius.circular(6)),
            ),
            child: Wrap(
              spacing: 3,
              children: [
                if (marks.favorite)
                  KurumiIcon(
                    KurumiIcons.favorite,
                    filled: true,
                    size: 14,
                    color: context.colors.upvoteColor,
                  ),
                if (marks.bookmarked || bookmarkedElsewhere)
                  KurumiIcon(
                    KurumiIcons.bookmark,
                    filled: marks.bookmarked,
                    size: 14,
                    color: context.colors.upvoteColor,
                  ),
                for (final site in sites)
                  ConfigAwareWebsiteLogo.fromConfig(
                    site.auth,
                    width: 14,
                    height: 14,
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
