// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../configs/config/types.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/listing/providers.dart';
import '../../posts/listing/types.dart';
import '../../posts/listing/widgets.dart';
import '../../posts/post/types.dart';
import 'multi_search_actions.dart';
import 'multi_search_blacklists.dart';
import 'multi_search_grid_item.dart';
import 'multi_search_post.dart';
import 'multi_search_post_actions.dart';

/// The images found on several sites, with actions for all of their copies.
class MultiSearchResults extends ConsumerWidget {
  const MultiSearchResults({
    required this.sites,
    required this.posts,
    required this.fetcher,
    this.header,
    this.badgeBuilder,
    this.reloads,
    super.key,
  });

  final List<BooruConfig> sites;

  /// Everything listed so far.
  final Iterable<MultiSearchPost> Function() posts;
  final PostsOrErrorCore<MultiSearchPost> Function(int page) fetcher;

  /// Shown above the grid's own header.
  final Widget? header;

  /// Shown on top of an image, unless it's null.
  final Widget? Function(BuildContext context, MultiSearchPost post)?
  badgeBuilder;

  /// Lists the posts again whenever it notifies.
  final Listenable? reloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.watch(multiSearchActionsProvider);

    return PostScope<MultiSearchPost>(
      // Each site keeps its own page, so there is no page to jump to.
      pageMode: PageMode.infinite,
      fetcher: fetcher,
      hiddenPostIdsFetcher: () => [
        for (final post in posts())
          if (actions.isHidden(post)) post.id,
      ],
      // An image counts as bookmarked if any site's copy is.
      bookmarkedUrlsResolver: (urls) => {
        for (final post in posts())
          if (post.copies.all.any(
            (copy) =>
                urls.contains(stableMediaLink(copy.post.originalImageUrl)),
          ))
            stableMediaLink(post.originalImageUrl),
      },
      tagsOf: (post) => {
        for (final copy in post.copies.all) ...copy.post.tags,
      },
      blacklistedTagsFetcher: () =>
          ref.read(multiSearchBlacklistedTagsProvider.future),
      builder: (context, controller) => _HiddenPostsListener(
        sites: sites,
        controller: controller,
        child: _ReloadListener(
          reloads: reloads,
          onReload: controller.refresh,
          child: PostGrid<MultiSearchPost>(
            controller: controller,
            sliverHeaders: [
              if (header case final header?) SliverToBoxAdapter(child: header),
            ],
            multiSelectActions: MultiSearchSelectionActions(
              controller: controller,
            ),
            itemBuilder: (context, index, scrollController, _) => _withBadge(
              context,
              controller.posts[index],
              MultiSearchGridItem(
                index: index,
                controller: controller,
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _withBadge(BuildContext context, MultiSearchPost post, Widget item) =>
      switch (badgeBuilder?.call(context, post)) {
        null => item,
        final badge => Stack(
          fit: StackFit.passthrough,
          children: [
            item,
            Positioned(left: 4, bottom: 4, child: IgnorePointer(child: badge)),
          ],
        ),
      };
}

class _ReloadListener extends StatefulWidget {
  const _ReloadListener({
    required this.reloads,
    required this.onReload,
    required this.child,
  });

  final Listenable? reloads;
  final VoidCallback onReload;
  final Widget child;

  @override
  State<_ReloadListener> createState() => _ReloadListenerState();
}

class _ReloadListenerState extends State<_ReloadListener> {
  void _reload() => widget.onReload();

  @override
  void initState() {
    super.initState();
    widget.reloads?.addListener(_reload);
  }

  @override
  void didUpdateWidget(_ReloadListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloads == widget.reloads) return;
    oldWidget.reloads?.removeListener(_reload);
    widget.reloads?.addListener(_reload);
  }

  @override
  void dispose() {
    widget.reloads?.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _HiddenPostsListener extends ConsumerWidget {
  const _HiddenPostsListener({
    required this.sites,
    required this.controller,
    required this.child,
  });

  final List<BooruConfig> sites;
  final PostGridController<MultiSearchPost> controller;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    for (final site in {for (final e in sites) e.auth.hiddenPostsSite}) {
      ref.listen(hiddenPostsProvider(site), (_, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) unawaited(controller.refreshHiddenPosts());
        });
      });
    }
    ref.listen(multiSearchBlacklistedTagsProvider, (_, next) {
      if (next.isLoading) return;
      if (next.valueOrNull case final tags?) {
        unawaited(controller.setBlacklistedTags(tags));
      }
    });

    return child;
  }
}
