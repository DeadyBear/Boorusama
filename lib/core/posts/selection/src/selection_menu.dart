// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:selection_mode/selection_mode.dart';

// Project imports:
import '../../../bookmarks/providers.dart';
import '../../../configs/config/providers.dart';
import '../../../downloads/downloader/providers.dart';
import '../../../save_everywhere/widgets.dart';
import '../../favorites/providers.dart';
import '../../hidden/providers.dart';
import '../../post/types.dart';
import 'bulk_post_actions.dart';

/// The context menu of a post in a listing. While posts are being selected, it
/// acts on all of them.
class PostListingContextMenu<T extends Post> extends StatefulWidget {
  const PostListingContextMenu({
    required this.post,
    required this.posts,
    required this.menuItemsBuilder,
    required this.child,
    super.key,
    this.extraActions,
    this.selectionItemsBuilder,
  });

  final T post;

  /// The listed posts, in the order they are selected by.
  final Iterable<T> Function() posts;

  /// Items for the single [post].
  final List<Widget> Function(BuildContext context) menuItemsBuilder;

  /// More items for the selected posts.
  final List<Widget> Function(List<T> selected)? extraActions;

  /// Replaces the items for the selected posts.
  final List<Widget> Function(
    List<T> selected,
    SelectionModeController selection,
  )?
  selectionItemsBuilder;
  final Widget child;

  @override
  State<PostListingContextMenu<T>> createState() =>
      _PostListingContextMenuState<T>();
}

class _PostListingContextMenuState<T extends Post>
    extends State<PostListingContextMenu<T>> {
  final _menu = KurumiContextMenuController();
  SelectionModeController? _selection;

  Timer? _hold;
  Offset? _start;
  var _held = false;
  var _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _selection = SelectionMode.maybeOf(context);
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  // Holding also starts a range selection, which wins over the menu's own long
  // press. The finger stays put for the menu, and moves to select a range.
  void _onDown(PointerDownEvent event) {
    _reset();
    if (!(_selection?.isActive ?? false) || event.buttons != kPrimaryButton) {
      return;
    }

    _start = event.position;
    _hold = Timer(kLongPressTimeout, () {
      _held = true;
      _hold = Timer(const Duration(milliseconds: 250), _show);
    });
  }

  void _onMove(PointerMoveEvent event) {
    final start = _start;
    if (start == null || (event.position - start).distance <= kTouchSlop) {
      return;
    }

    if (_shown) _menu.hide();
    _reset();
  }

  void _onUp(PointerUpEvent event) {
    if (_held && !_shown) _show();
    _reset();
  }

  void _show() {
    final start = _start;
    if (!mounted || start == null) return;

    _hold?.cancel();
    _shown = true;
    _menu.showAt(start);
  }

  void _reset() {
    _hold?.cancel();
    _start = null;
    _held = false;
    _shown = false;
  }

  List<Widget> _items(BuildContext context) {
    final selection = _selection;
    if (selection == null || !selection.isActive) {
      return widget.menuItemsBuilder(context);
    }

    final selected = selection
        .selectedFrom<T>(widget.posts().toList())
        .toList();
    final posts = selected.isEmpty ? [widget.post] : selected;

    if (widget.selectionItemsBuilder case final builder?) {
      return builder(posts, selection);
    }

    return [
      _SelectionMenuItems(
        posts: posts,
        selection: selection,
        feedbackContext: this.context,
        extraActions: widget.extraActions?.call(posts) ?? const [],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onUp,
    onPointerCancel: (_) => _reset(),
    child: KurumiContextMenu(
      controller: _menu,
      menuItemsBuilder: _items,
      child: widget.child,
    ),
  );
}

class _SelectionMenuItems extends ConsumerWidget {
  const _SelectionMenuItems({
    required this.posts,
    required this.selection,
    required this.feedbackContext,
    required this.extraActions,
  });

  final List<Post> posts;
  final SelectionModeController selection;

  /// The menu closes on tap, so this has to outlive it.
  final BuildContext feedbackContext;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.post;
    final auth = ref.watchConfigAuth;
    final actions = ref.watch(bulkPostActionsProvider);
    final download = ref.watch(
      downloadNotifierProvider(
        ref.watch(
          downloadNotifierParamsProvider((auth, ref.watchConfigDownload)),
        ),
      ).notifier,
    );
    final bookmarks = ref.watch(bookmarkProvider).valueOrNull;
    final bookmarkNotifier = ref.watch(bookmarkProvider.notifier);
    final bookmarked = [
      for (final post in posts)
        if (bookmarks?.isBookmarked(post, auth.booruIdHint) ?? false) post,
    ];
    final hiddenIds = ref.watch(hiddenPostsProvider(auth.hiddenPostsSite));
    final allHidden = posts.every((post) => hiddenIds.contains(post.id));
    final canLike =
        ref.watch(booruLoginDetailsProvider(auth)).hasLogin() &&
        ref.watch(canFavoriteProvider(auth));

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
          () => unawaited(download.bulkDownload(posts)),
        ),
        if (bookmarked.length < posts.length)
          tile(
            t.detail.add_to_bookmark,
            () => unawaited(
              bookmarkNotifier.addBookmarksWithToast(auth, auth.url, posts),
            ),
          ),
        if (bookmarked.isNotEmpty)
          tile(
            t.detail.remove_from_bookmark,
            () => unawaited(actions.removeBookmarks(auth, bookmarked)),
          ),
        if (canLike)
          tile(
            t.action.favorite,
            () => unawaited(actions.like(auth, posts)),
          ),
        tile(
          context.t.save_everywhere.title,
          () => unawaited(saveAllEverywhere(feedbackContext, posts, auth)),
        ),
        tile(
          allHidden ? t.bulk.unhide : t.bulk.hide,
          () => actions.setHidden(auth, posts, hidden: !allHidden),
        ),
        ...extraActions,
      ],
    );
  }
}
