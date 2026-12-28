// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../boorus/engine/providers.dart';
import '../../boorus/engine/types.dart';
import '../../configs/config/types.dart';
import '../../posts/details/providers.dart';
import '../../posts/details/types.dart';
import '../../posts/details/widgets.dart';
import '../../posts/details_parts/types.dart';
import '../../posts/details_parts/widgets.dart';
import '../../posts/hidden/widgets.dart';
import '../../posts/listing/providers.dart';
import '../../posts/post/types.dart';
import '../../posts/shares/widgets.dart';
import '../../tags/tag/providers.dart';
import '../../tags/tag/types.dart';
import '../../themes/theme/types.dart';
import '../../widgets/adaptive_button_row.dart';
import '../../widgets/booru_menu_button_row.dart';
import 'multi_search_post.dart';
import 'multi_search_post_actions.dart';
import 'routes.dart';

class MultiSearchDetailsPage extends ConsumerStatefulWidget {
  const MultiSearchDetailsPage({
    required this.controller,
    required this.initialIndex,
    required this.initialThumbnailUrl,
    super.key,
  });

  final PostGridController<MultiSearchPost> controller;
  final int initialIndex;
  final String? initialThumbnailUrl;

  @override
  ConsumerState<MultiSearchDetailsPage> createState() =>
      _MultiSearchDetailsPageState();
}

class _MultiSearchDetailsPageState
    extends ConsumerState<MultiSearchDetailsPage> {
  /// Some sites list posts without the links of their files.
  late final _feed = LazyPostFeed<MultiSearchPost>(
    widget.controller,
    needsLoad: (post) => _isPartial(post.primary),
    load: _complete,
    previewUrlOf: (post) => post.thumbnailImageUrl,
  );

  BooruRepository? _repositoryOf(PostCopy copy) => ref
      .read(booruEngineRegistryProvider)
      .getRepository(copy.site.auth.booruType);

  bool _isPartial(PostCopy copy) =>
      _repositoryOf(copy)?.isPartialPost(copy.site.auth, copy.post) ?? false;

  Future<MultiSearchPost> _complete(MultiSearchPost post) async {
    // Another site may have listed all of it.
    for (final copy in post.copies.all) {
      if (!_isPartial(copy)) return post.withPrimary(copy);
    }

    final copy = post.primary;
    final full = await _repositoryOf(
      copy,
    )!.completePost(copy.site.auth, copy.post);
    final completed = (site: copy.site, post: full);
    post.copies.replace(completed);

    return post.withPrimary(completed);
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PostDetailsScope<MultiSearchPost>(
    initialIndex: widget.initialIndex,
    initialThumbnailUrl: widget.initialThumbnailUrl,
    feed: _feed,
    dislclaimer: null,
    child: const _MultiSearchDetailsView(),
  );
}

final _uiBuilder = PostDetailsUIBuilder(
  preview: {
    DetailsPart.toolbar: (context) => const MultiSearchPostToolbar(),
  },
  full: {
    DetailsPart.toolbar: (context) => const MultiSearchPostToolbar(),
    DetailsPart.source: (context) => const _SitesSection(),
    DetailsPart.tags: (context) => const _TagsSection(),
    DetailsPart.fileDetails: (context) =>
        const DefaultInheritedFileDetailsSection<MultiSearchPost>(),
  },
);

class _MultiSearchDetailsView extends ConsumerStatefulWidget {
  const _MultiSearchDetailsView();

  @override
  ConsumerState<_MultiSearchDetailsView> createState() =>
      _MultiSearchDetailsViewState();
}

class _MultiSearchDetailsViewState
    extends ConsumerState<_MultiSearchDetailsView> {
  final _transformController = TransformationController();
  final _isInitPage = ValueNotifier(true);

  @override
  void dispose() {
    _transformController.dispose();
    _isInitPage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = PostDetails.of<MultiSearchPost>(context);
    final posts = data.posts;

    return PostDetailsPageScaffold<MultiSearchPost>(
      isInitPage: _isInitPage,
      transformController: _transformController,
      controller: data.controller,
      posts: posts,
      // Gestures are set per site and act on a single copy.
      postGestureHandlerBuilder: null,
      gestureConfig: null,
      layoutConfig: null,
      uiBuilder: _uiBuilder,
      preferredParts: _uiBuilder.full.keys.toSet(),
      preferredPreviewParts: _uiBuilder.preview.keys.toSet(),
      actions: const [],
      itemBuilder: (context, index) {
        final site = posts[index].primary.site;
        final viewer = site.viewer;
        final resolver = ref.watch(mediaUrlResolverProvider(site.auth));

        return PostDetailsItem<MultiSearchPost>(
          index: index,
          posts: posts,
          transformController: _transformController,
          isInitPageListenable: _isInitPage,
          authConfig: site.auth,
          viewerConfig: viewer,
          gestureConfig: null,
          imageCacheManager: null,
          detailsController: data.controller,
          imageUrlBuilder: (post) =>
              resolver.resolveMediaUrl(post.primary.post, viewer),
          mediaAspectRatioBuilder: (post) =>
              resolver.resolveMediaAspectRatio(post.primary.post, viewer),
          videoAspectRatioBuilder: (post) =>
              resolver.resolveVideoAspectRatio(post.primary.post, viewer),
        );
      },
    );
  }
}

class MultiSearchPostToolbar extends ConsumerWidget {
  const MultiSearchPostToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<MultiSearchPost>(context);
    final pageView = PostDetailsPageViewScope.of(context);

    return SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: post.copies,
        builder: (context, _) => Consumer(
          builder: (context, ref, _) {
            final commands = MultiSearchCommands(context, ref);
            final marks = ref.watchMarks(post, load: true);
            final site = post.primary.site;
            final t = context.t.post;

            return BooruMenuButtonRow(
              maxVisibleButtons: 5,
              buttons: [
                ButtonData(
                  required: true,
                  title: t.action.favorite,
                  widget: IconButton(
                    splashRadius: 16,
                    tooltip: marks.favorite
                        ? t.action.unfavorite
                        : t.action.favorite,
                    onPressed: () => unawaited(
                      commands.toggleFavorite(post, favorite: marks.favorite),
                    ),
                    icon: KurumiIcon(
                      KurumiIcons.favorite,
                      filled: marks.favorite,
                      color: marks.favorite ? context.colors.upvoteColor : null,
                    ),
                  ),
                ),
                ButtonData(
                  required: true,
                  title: t.action.bookmark,
                  widget: IconButton(
                    splashRadius: 16,
                    tooltip: marks.bookmarked
                        ? t.detail.remove_from_bookmark
                        : t.detail.add_to_bookmark,
                    onPressed: () => unawaited(
                      commands.toggleBookmark(
                        post,
                        bookmarked: marks.bookmarked,
                      ),
                    ),
                    icon: KurumiIcon(
                      KurumiIcons.bookmark,
                      filled: marks.bookmarked,
                      color: marks.bookmarked
                          ? context.colors.upvoteColor
                          : null,
                    ),
                  ),
                ),
                ButtonData(
                  required: true,
                  title: context.t.download.download,
                  widget: IconButton(
                    splashRadius: 16,
                    tooltip: context.t.download.download,
                    onPressed: () => unawaited(commands.download(post)),
                    icon: const KurumiIcon(KurumiIcons.download),
                  ),
                ),
                ButtonData(
                  required: true,
                  title: t.action.share,
                  widget: SharePostButton(
                    post: post.primary.post,
                    auth: site.auth,
                    configViewer: site.viewer,
                    download: site.download,
                  ),
                ),
                SimpleButtonData(
                  icon: marks.hidden
                      ? KurumiIcons.visibleLegacy.data
                      : KurumiIcons.hiddenLegacy.data,
                  title: marks.hidden ? t.action.unhide : t.action.hide,
                  onPressed: () =>
                      commands.toggleHidden(post, hidden: marks.hidden),
                ),
                hideArtistButtonData(
                  context,
                  ref,
                  post: post.primary.post,
                  config: site.auth,
                ),
                for (final (:site, :url) in multiSearchLinks(ref, post))
                  SimpleButtonData(
                    icon: KurumiIcons.openInBrowserLegacy.data,
                    title: context.t.multi_search.open_on(site: site),
                    onPressed: () => commands.openInBrowser(url),
                  ),
                SimpleButtonData(
                  icon: KurumiIcons.slideshowLegacy.data,
                  title: t.action.slideshow,
                  onPressed: pageView.startSlideshow,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SitesSection extends ConsumerWidget {
  const _SitesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<MultiSearchPost>(context);

    return SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: post.copies,
        builder: (context, _) => ListTile(
          dense: true,
          title: Text(context.t.multi_search.found_on),
          subtitle: Text(
            {for (final copy in post.copies.all) copy.site.name}.join(', '),
          ),
        ),
      ),
    );
  }
}

class _TagsSection extends ConsumerStatefulWidget {
  const _TagsSection();

  @override
  ConsumerState<_TagsSection> createState() => _TagsSectionState();
}

class _TagsSectionState extends ConsumerState<_TagsSection> {
  // Some sites need a request to tell which tag is the artist and so on.
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final post = InheritedPost.of<MultiSearchPost>(context);

    void search(String tag) =>
        goToMultiSearchPage(ref, query: tag.replaceAll(' ', '_'));

    return SliverToBoxAdapter(
      child: switch (_groups(post)) {
        (:final copy, :final groups) => TagsTile(
          post: copy.post,
          tags: groups,
          auth: copy.site.auth,
          onExpand: () => setState(() => _expanded = true),
          onTagTap: (tag) => search(tag.rawName),
        ),
        null => BasicTagsTile(
          post: post.primary.post,
          tags: post.tags,
          auth: post.primary.site.auth,
          onTagTap: search,
        ),
      },
    );
  }

  /// Tags by category from the first site that has them, null when none does.
  /// The groups are null while loading.
  ({PostCopy copy, List<TagGroupItem>? groups})? _groups(
    MultiSearchPost post,
  ) {
    if (!_expanded) return (copy: post.primary, groups: null);

    for (final copy in post.copies.all) {
      final groups = ref.watch(
        tagGroupsProvider((copy.site.auth, copy.post)),
      );
      if (groups.valueOrNull case final value? when value.isNotEmpty) {
        return (copy: copy, groups: value);
      }
      if (groups.isLoading) return (copy: copy, groups: null);
    }

    return null;
  }
}
