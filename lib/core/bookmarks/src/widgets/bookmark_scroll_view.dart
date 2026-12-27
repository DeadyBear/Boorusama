// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:selection_mode/selection_mode.dart';
import 'package:sliver_tools/sliver_tools.dart';

// Project imports:
import '../../../images/manual_loading.dart';
import '../../../../foundation/info/package_info.dart';
import '../../../../foundation/loggers.dart';
import '../../../../foundation/url_launcher.dart';
import '../../../boorus/engine/providers.dart';
import '../../../config_widgets/website_logo.dart';
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../posts/listing/providers.dart';
import '../../../posts/listing/widgets.dart';
import '../../../posts/post/types.dart';
import '../../../widgets/widgets.dart';
import '../../types.dart';
import '../data/bookmark_convert.dart';
import '../data/providers.dart';
import '../providers/bookmark_links.dart';
import '../providers/bookmark_provider.dart';
import '../providers/bookmark_shuffle_provider.dart';
import '../providers/bookmarked_sites.dart';
import '../providers/local_providers.dart';
import '../routes/route_utils.dart';
import 'bookmark_appbar.dart';
import 'bookmark_booru_type_selector.dart';
import 'bookmark_search_bar.dart';
import 'bookmark_shuffle_button.dart';
import 'bookmark_sort_button.dart';

class BookmarkScrollView extends ConsumerStatefulWidget {
  const BookmarkScrollView({
    required this.scrollController,
    required this.searchController,
    super.key,
  });

  final AutoScrollController scrollController;
  final TextEditingController searchController;

  @override
  ConsumerState<BookmarkScrollView> createState() => _BookmarkScrollViewState();
}

class _BookmarkScrollViewState extends ConsumerState<BookmarkScrollView> {
  final _selectionModeController = SelectionModeController();

  @override
  void dispose() {
    _selectionModeController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawPostScope<BookmarkPost>(
      onError: (message) {
        ref.read(loggerProvider).error('Bookmark Listing', message);
      },
      fetcher: (page) => TaskEither.Do(
        ($) async {
          final sortType = ref.read(selectedBookmarkSortTypeProvider);
          final selectedBooruUrl = ref.read(selectedBooruUrlProvider);
          final shuffleState = ref.read(bookmarkShuffleProvider);
          final bookmarks = filterBookmarks(
            merge: ref.read(mergeBookmarksProvider),
            query: widget.searchController.text,
            bookmarks: await (await ref.read(bookmarkRepoProvider.future))
                .getAllBookmarksOrEmpty(
                  imageUrlResolver: (booruId) =>
                      ref.read(bookmarkUrlResolverProvider(booruId)),
                ),
            sortType: sortType,
            selectedBooruUrl: selectedBooruUrl,
            shuffleState: shuffleState,
          );
          final posts = [
            for (final group in bookmarks) group.first.toPost(copies: group),
          ];

          return page == 1
              ? PostResult(
                  posts: posts,
                  total: posts.length,
                )
              : PostResult.empty();
        },
      ),
      builder: (context, controller) => Consumer(
        builder: (context, ref, child) {
          ref
            ..listen(selectedBooruUrlProvider, (_, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.refresh();
              });
            })
            ..listen(bookmarkProvider, (previous, next) {
              final previousBookmarks = previous?.valueOrNull?.bookmarks;
              final nextBookmarks = next.valueOrNull?.bookmarks;

              if (previousBookmarks == null ||
                  nextBookmarks == null ||
                  previousBookmarks == nextBookmarks) {
                return;
              }

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) controller.refresh();
              });
            })
            ..listen(mergeBookmarksProvider, (_, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.refresh();
              });
            })
            ..listen(selectedBookmarkSortTypeProvider, (_, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.refresh();
              });
            })
            ..listen(bookmarkShuffleProvider, (_, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.refresh();
              });
            });

          final auth = ref.watchConfigAuth;
          final download = ref.watchConfigDownload;

          return PostGrid(
            selectionModeController: _selectionModeController,
            scrollController: widget.scrollController,
            controller: controller,
            enablePullToRefresh: true,
            multiSelectActions: DefaultMultiSelectionActions(
              postController: controller,
              bookmark: false,
              onBulkDownload: (selectedPosts) {
                ref
                    .read(bookmarkProvider.notifier)
                    .downloadBookmarks(
                      auth,
                      download,
                      selectedPosts.map((e) => e.bookmark).toList(),
                    );
              },
              extraActions: (selectedPosts) => [
                MultiSelectButton(
                  onPressed: selectedPosts.isNotEmpty
                      ? () {
                          ref.bookmarks.removeWithUndo(
                            context,
                            selectedPosts.expand((e) => e.copies).toList(),
                          );
                          _selectionModeController.disable();
                        }
                      : null,
                  icon: const KurumiIcon(KurumiIcons.bookmarkRemove),
                  name: 'Remove',
                ),
              ],
            ),
            header: Container(
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ValueListenableBuilder(
                      valueListenable: controller.itemsNotifier,
                      builder: (_, posts, _) => Text(
                        context.t.bookmark.counter(n: posts.length),
                        style: Kurumi.themeOf(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LoadAllImagesButton(posts: () => controller.items),
                      PostGridConfigIconButton(
                        postController: controller,
                        showBlacklist: false,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            itemBuilder: (context, index, autoScrollController, useHero) =>
                _buildItem(
                  index,
                  controller,
                ),
            sliverHeaders: [
              SliverAppBar(
                floating: true,
                snap: true,
                pinned: true,
                automaticallyImplyLeading: false,
                titleSpacing: 0,
                backgroundColor: Kurumi.themeOf(context).colorScheme.surface,
                title: BookmarkAppBar(
                  controller: controller,
                ),
              ),
            ],
            persistentSliverHeaders: [
              SliverToBoxAdapter(
                child: BookmarkSearchBar(
                  controller: widget.searchController,
                  postController: controller,
                ),
              ),
              const SliverPinnedHeader(
                child: BookmarkBooruSourceUrlSelector(),
              ),
              const SliverSizedBox(height: 8),
              ValueListenableBuilder(
                valueListenable: controller.itemsNotifier,
                builder: (_, posts, _) => posts.isNotEmpty
                    ? const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              BookmarkSortButton(),
                              BookmarkShuffleButton(),
                            ],
                          ),
                        ),
                      )
                    : const SliverSizedBox.shrink(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildItem(
    int index,
    PostGridController<BookmarkPost> controller,
  ) {
    final edit = ref.watch(bookmarkEditProvider);
    final auth = ref.watchConfigAuth;

    return ValueListenableBuilder(
      valueListenable: controller.itemsNotifier,
      // Has its own ref, so that links are only renewed while it's visible.
      builder: (_, posts, _) => Consumer(
        builder: (context, ref, _) {
          final listed = posts[index];
          // Null until links that expired are renewed.
          final links = ref.watch(bookmarkLinksProvider);
          final shown = links.isStale(listed.bookmark)
              ? ref.watch(shownBookmarkProvider(listed.bookmark)).valueOrNull
              : links.latest(listed.bookmark);
          final post = shown?.toPost(copies: listed.copies) ?? listed;
          final imageUrl = switch (shown) {
            final e? => e.isVideo ? e.thumbnailUrl : e.sampleUrl,
            null => _workingUrl(listed.thumbnailImageUrl),
          };

          return Stack(
            children: [
              BookmarkContextMenu(
                post: post,
                index: index,
                controller: controller,
                child: DefaultImageGridItem(
                  index: index,
                  autoScrollController: widget.scrollController,
                  controller: controller,
                  imageUrl: imageUrl,
                  placeholderUrl: _workingUrl(post.thumbnailImageUrl),
                  imageCacheManager: ref.watch(
                    bookmarkImageCacheManagerProvider,
                  ),
                  useHero: false,
                  config: auth,
                  imageConfig: ref
                      .watch(
                        firstMatchingConfigByBooruTypeProvider((
                          post.bookmark.booruId,
                          Uri.tryParse(post.bookmark.sourceUrl)?.host ?? '',
                        )),
                      )
                      ?.auth,
                  leadingIcons: [
                    // One for each site.
                    for (final url in {
                      for (final copy in post.copies)
                        siteHostOf(copy.sourceUrl): copy.sourceUrl,
                    }.values)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ConfigAwareWebsiteLogo(url: url),
                      ),
                  ],
                  onTap: () {
                    goToBookmarkDetailsPage(
                      ref,
                      index,
                      initialThumbnailUrl: imageUrl,
                      controller: controller,
                    );
                  },
                ),
              ),
              if (edit)
                Positioned(
                  top: 5,
                  right: 5,
                  child: KurumiCircularIconButton(
                    padding: const EdgeInsets.all(4),
                    icon: const KurumiIcon(KurumiIcons.close),
                    onPressed: () =>
                        ref.bookmarks.removeWithUndo(context, post.copies),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _workingUrl(String url) => isExpiredMediaLink(url) ? '' : url;

class BookmarkContextMenu extends ConsumerWidget {
  const BookmarkContextMenu({
    super.key,
    required this.post,
    required this.index,
    required this.controller,
    required this.child,
  });

  final BookmarkPost post;
  final int index;
  final PostGridController<BookmarkPost> controller;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = ref.watchConfigSearch;
    final auth = search.auth;
    final loginDetails = ref.watch(booruLoginDetailsProvider(auth));
    final download = ref.watchConfigDownload;

    return KurumiContextMenu(
      menuItemsBuilder: (_) => [
        LoadImageContextMenuTile(post: post),
        KurumiContextMenuTile(
          title: context.t.download.download,
          onTap: () => ref.bookmarks.downloadBookmarks(
            auth,
            download,
            [post.bookmark],
          ),
        ),
        KurumiContextMenuTile(
          title: post.copies.length > 1
              ? context.t.bookmark.remove_copies(n: post.copies.length)
              : context.t.post.detail.remove_from_bookmark,
          onTap: () => ref.bookmarks.removeWithUndo(context, post.copies),
        ),
        if (!loginDetails.hasStrictSFW)
          KurumiContextMenuTile(
            title: 'Open source in browser',
            onTap: () => launchExternalUrlString(
              post.bookmark.sourceUrl,
              launcher: ref.read(externalUrlLauncherProvider),
            ),
          ),
        // The one above opens the first.
        if (!loginDetails.hasStrictSFW)
          for (final copy in post.copies.skip(1))
            KurumiContextMenuTile(
              title: context.t.bookmark.open_on(
                site: siteHostOf(copy.sourceUrl),
              ),
              onTap: () => launchExternalUrlString(
                copy.sourceUrl,
                launcher: ref.read(externalUrlLauncherProvider),
              ),
            ),
        if (ref.watch(isDevEnvironmentProvider))
          if (post.bookmark.booruId == auth.booruId)
            if (ref.watch(booruBuilderProvider(auth))?.sessionRestoreBuilder
                case final builder?)
              if (post.toPaginationSnapshot() case final snapshot?)
                KurumiContextMenuTile(
                  title: "Restore this bookmark's session",
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (context) => builder(
                        context,
                        snapshot,
                      ),
                    );
                  },
                ),
      ],
      child: child,
    );
  }
}
