// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../images/manual_loading.dart';
import '../../../foundation/url_launcher.dart';
import '../../bookmarks/providers.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../following/widgets.dart';
import '../../image_search/widgets.dart';
import '../../posts/favorites/providers.dart';
import '../../posts/hidden/providers.dart';
import '../../posts/hidden/widgets.dart';
import '../../posts/listing/providers.dart';
import '../../posts/post/providers.dart';
import '../../posts/selection/widgets.dart';
import '../../save_everywhere/widgets.dart';
import '../../tags/edit/widgets.dart';
import '../../widgets/widgets.dart';
import 'multi_search_actions.dart';
import 'multi_search_bulk_actions.dart';
import 'multi_search_post.dart';

/// Marked if any copy is marked, so the image looks the same from every site.
typedef MultiSearchMarks = ({bool favorite, bool bookmarked, bool hidden});

extension MultiSearchMarksX on WidgetRef {
  MultiSearchMarks watchMarks(MultiSearchPost post, {bool load = false}) {
    final bookmarks = watch(bookmarkProvider).valueOrNull;
    var favorite = false;
    var bookmarked = false;
    var hidden = false;

    for (final (:site, post: copy) in post.copies.all) {
      final auth = site.auth;
      final status = watch(copyFavoriteStatusProvider((auth, copy)));
      if (load &&
          status == null &&
          watch(booruLoginDetailsProvider(auth)).hasLogin() &&
          watch(canFavoriteProvider(auth))) {
        watch(favoriteStatusLoaderProvider((auth, copy.id)));
      }

      favorite |= status ?? false;
      bookmarked |= bookmarks?.isBookmarked(copy, auth.booruIdHint) ?? false;
      hidden |= watch(
        hiddenPostsProvider(
          auth.hiddenPostsSite,
        ).select((ids) => ids.contains(copy.id)),
      );
    }

    return (favorite: favorite, bookmarked: bookmarked, hidden: hidden);
  }
}

/// Runs actions with feedback. [context] has to outlive the menu it came from.
class MultiSearchCommands {
  MultiSearchCommands(this.context, WidgetRef ref)
    : _actions = ref.read(multiSearchActionsProvider),
      _bookmarks = ref.read(bookmarkProvider.notifier),
      _launcher = ref.read(externalUrlLauncherProvider);

  final BuildContext context;
  final MultiSearchActions _actions;
  final BookmarkNotifier _bookmarks;
  final ExternalUrlLauncher _launcher;

  Future<void> toggleFavorite(
    MultiSearchPost post, {
    required bool favorite,
  }) async {
    final outcome = favorite
        ? await _actions.unfavorite(post)
        : await _actions.favorite(post);
    if (!favorite && outcome.done.isNotEmpty) _actions.saveElsewhere([post]);
    if (!context.mounted) return;

    final t = context.t.multi_search;
    if (outcome.done.isEmpty && outcome.failed.isEmpty) {
      Kurumi.showErrorToast(context, t.login_to_like);
      return;
    }
    _report(outcome, success: favorite ? t.unliked : t.liked);
  }

  Future<void> toggleBookmark(
    MultiSearchPost post, {
    required bool bookmarked,
  }) async {
    if (bookmarked) {
      final saved = await _actions.bookmarksOf([post]);
      if (!context.mounted || saved.isEmpty) return;
      await _bookmarks.removeWithUndo(context, saved);
      return;
    }

    final outcome = await _actions.saveBookmark(post);
    if (outcome.done.isNotEmpty) _actions.saveElsewhere([post]);
    if (!context.mounted) return;
    _report(outcome, success: context.t.multi_search.bookmarked);
  }

  Future<void> download(MultiSearchPost post) async {
    final outcome = await _actions.download(post);
    if (outcome == null || outcome.failed.isEmpty || !context.mounted) return;
    _report(outcome, success: null);
  }

  void toggleHidden(MultiSearchPost post, {required bool hidden}) {
    if (!hidden && context.mounted) {
      final colors = Theme.of(context).colorScheme;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(12, 4, 12, kToolbarHeight + 16),
            backgroundColor: colors.inverseSurface,
            content: Text(
              context.t.post.hidden,
              style: TextStyle(color: colors.onInverseSurface),
            ),
            action: SnackBarAction(
              label: context.t.favorite_tags.undo,
              textColor: colors.onInverseSurface,
              onPressed: () =>
                  unawaited(_actions.setHidden(post, hidden: false)),
            ),
          ),
        );
    }

    unawaited(_actions.setHidden(post, hidden: !hidden));
  }

  void openInBrowser(String url) =>
      unawaited(launchExternalUrlString(url, launcher: _launcher));

  void _report(
    MultiSearchOutcome outcome, {
    required String Function({required Object n})? success,
  }) {
    if (outcome.failed.isNotEmpty) {
      Kurumi.showErrorToast(
        context,
        context.t.multi_search.failed_on(
          sites: outcome.failed.map((e) => e.name).join(', '),
        ),
      );
    } else if (success != null) {
      Kurumi.showSuccessToast(
        context,
        success(n: outcome.done.length),
        duration: KurumiDurations.shortToast,
      );
    }
  }
}

/// Post pages by site, for the sites that have them.
List<({String site, String url})> multiSearchLinks(
  WidgetRef ref,
  MultiSearchPost post,
) => [
  for (final copy in post.copies.all)
    if (ref.watch(postLinkGeneratorProvider(copy.site.auth)).getLink(copy.post)
        case final url when url.isNotEmpty)
      (site: copy.site.name, url: url),
];

class MultiSearchPostContextMenu extends ConsumerWidget {
  const MultiSearchPostContextMenu({
    required this.post,
    required this.index,
    required this.posts,
    required this.child,
    super.key,
  });

  final MultiSearchPost post;
  final int index;

  /// The listed posts, in the order they are selected by.
  final Iterable<MultiSearchPost> Function() posts;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commands = MultiSearchCommands(context, ref);
    final selection = SelectionMode.maybeOf(context);

    return PostListingContextMenu<MultiSearchPost>(
      post: post,
      posts: posts,
      selectionItemsBuilder: (selected, selection) => [
        _SelectionMenuItems(posts: selected, selection: selection),
      ],
      menuItemsBuilder: (context) => [
        KurumiContextMenuTile(
          title: context.t.download.download,
          onTap: () => unawaited(commands.download(post)),
        ),
        _MarkTiles(post: post, commands: commands),
        const KurumiContextMenuDivider(),
        _LinkTiles(post: post, commands: commands),
        if (selection != null) ...[
          const KurumiContextMenuDivider(),
          KurumiContextMenuTile(
            title: context.t.generic.action.select,
            onTap: () => selection.enable(initialSelected: [index]),
          ),
        ],
      ],
      child: child,
    );
  }
}

class _SelectionMenuItems extends ConsumerWidget {
  const _SelectionMenuItems({required this.posts, required this.selection});

  final List<MultiSearchPost> posts;
  final SelectionModeController selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.post;
    final actions = ref.watch(multiSearchBulkActionsProvider);
    final marks = [for (final post in posts) ref.watchMarks(post)];
    final bookmarked = [
      for (final (i, post) in posts.indexed)
        if (marks[i].bookmarked) post,
    ];
    final allHidden = marks.every((e) => e.hidden);

    Widget tile(String title, VoidCallback onTap) => KurumiContextMenuTile(
      title: title,
      onTap: () {
        onTap();
        selection.disable();
      },
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        KurumiContextMenuTile(
          title: t.bulk.selected(n: posts.length),
          enabled: false,
        ),
        const KurumiContextMenuDivider(),
        tile(
          context.t.download.download,
          () => unawaited(actions.download(posts)),
        ),
        if (bookmarked.length < posts.length)
          tile(
            t.detail.add_to_bookmark,
            () => unawaited(actions.bookmark(posts)),
          ),
        if (bookmarked.isNotEmpty)
          tile(
            t.detail.remove_from_bookmark,
            () => unawaited(actions.removeBookmarks(bookmarked)),
          ),
        tile(t.action.favorite, () => unawaited(actions.like(posts))),
        tile(
          allHidden ? t.bulk.unhide : t.bulk.hide,
          () => actions.setHidden(posts, hidden: !allHidden),
        ),
      ],
    );
  }
}

/// The toolbar shown while images are being selected.
class MultiSearchSelectionActions extends ConsumerWidget {
  const MultiSearchSelectionActions({required this.controller, super.key});

  final PostGridController<MultiSearchPost> controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = SelectionMode.of(context);
    final actions = ref.watch(multiSearchBulkActionsProvider);

    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) {
        final posts = selection.selectedFrom(controller.posts).toList();

        Widget button(
          String name,
          KurumiIconGlyph icon,
          VoidCallback onPressed,
        ) => MultiSelectButton(
          name: name,
          icon: KurumiIcon(icon),
          onPressed: posts.isEmpty
              ? null
              : () {
                  onPressed();
                  selection.disable();
                },
        );

        return MultiSelectionActionBar(
          children: [
            button(
              context.t.download.download,
              KurumiIcons.download,
              () => unawaited(actions.download(posts)),
            ),
            button(
              context.t.post.action.bookmark,
              KurumiIcons.bookmarkAdd,
              () => unawaited(actions.bookmark(posts)),
            ),
            button(
              context.t.post.bulk.hide,
              KurumiIcons.hiddenLegacy,
              () => actions.setHidden(posts, hidden: true),
            ),
          ],
        );
      },
    );
  }
}

class _MarkTiles extends ConsumerWidget {
  const _MarkTiles({required this.post, required this.commands});

  final MultiSearchPost post;
  final MultiSearchCommands commands;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marks = ref.watchMarks(post, load: true);
    final t = context.t.post;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        KurumiContextMenuTile(
          title: marks.favorite ? t.action.unfavorite : t.action.favorite,
          onTap: () => unawaited(
            commands.toggleFavorite(post, favorite: marks.favorite),
          ),
        ),
        KurumiContextMenuTile(
          title: marks.bookmarked
              ? t.detail.remove_from_bookmark
              : t.detail.add_to_bookmark,
          onTap: () => unawaited(
            commands.toggleBookmark(post, bookmarked: marks.bookmarked),
          ),
        ),
        KurumiContextMenuTile(
          title: marks.hidden ? t.action.unhide : t.action.hide,
          onTap: () => commands.toggleHidden(post, hidden: marks.hidden),
        ),
        LoadImageContextMenuTile(post: post),
        BookmarkCheckContextMenuTile(
          post: post.primary.post,
          config: post.primary.site.auth,
          feedbackContext: commands.context,
        ),
        FollowArtistContextMenuTile(
          post: post.primary.post,
          config: post.primary.site.auth,
          feedbackContext: commands.context,
        ),
        HideArtistContextMenuTile(
          post: post.primary.post,
          config: post.primary.site.auth,
          feedbackContext: commands.context,
        ),
        ImageSearchContextMenuTile(
          post: post.primary.post,
          config: post.primary.site.auth,
        ),
      ],
    );
  }
}

class _LinkTiles extends ConsumerWidget {
  const _LinkTiles({required this.post, required this.commands});

  final MultiSearchPost post;
  final MultiSearchCommands commands;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (:site, :url) in multiSearchLinks(ref, post))
        KurumiContextMenuTile(
          title: context.t.multi_search.open_on(site: site),
          onTap: () => commands.openInBrowser(url),
        ),
      for (final copy in post.copies.all)
        TagEditContextMenuTile(
          post: copy.post,
          config: copy.site.auth,
          siteName: copy.site.name,
        ),
    ],
  );
}
