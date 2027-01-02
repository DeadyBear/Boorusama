// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../foundation/clipboard.dart';
import '../../../../blacklists/providers.dart';
import '../../../../following/widgets.dart';
import '../../../../multi_search/routes.dart';
import '../../../../my_lists/widgets.dart';
import '../../../../search/search/routes.dart';
import '../../../categories/types.dart';

class GeneralTagContextMenu extends ConsumerWidget
    with TagContextMenuItemsMixin {
  const GeneralTagContextMenu({
    required this.tag,
    required this.child,
    super.key,
    this.itemBindings = const {},
    this.favoriteItemBuilder,
    this.isArtist = false,
    this.category,
    this.source,
  });

  final String tag;

  /// Offers to follow the artist.
  final bool isArtist;

  /// Null if it isn't known.
  final TagCategory? category;

  /// The post whose tag it is, if it's shown with one.
  final TaggedPost? source;
  final Widget Function(BuildContext context, WidgetRef ref)?
  favoriteItemBuilder;
  final Widget child;
  final Map<String, void Function()> itemBindings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalNotifier = ref.watch(globalBlacklistedTagsProvider.notifier);

    return KurumiContextMenu(
      menuItemsBuilder: (_) => [
        copyButton(context, tag),
        searchButton(ref, tag),
        KurumiContextMenuTile(
          title: context.t.tags.actions.search_multi,
          // Spaces separate tags there.
          onTap: () =>
              goToMultiSearchPage(ref, query: tag.replaceAll(' ', '_')),
        ),
        if (isArtist)
          FollowTagContextMenuTile(tag: tag)
        else ...[
          ...favoriteMenuTiles(
            context,
            ref,
            tag,
            category: category,
            source: source,
          ),
          KurumiContextMenuTile(
            title: context.t.my_lists.add_tag,
            onTap: () => showAddTagSheet(context, tag),
          ),
        ],
        ?favoriteItemBuilder?.call(context, ref),
        KurumiContextMenuTile(
          title: context.t.tags.actions.add_to_blacklist_global,
          onTap: () {
            globalNotifier.addTagWithToast(context, tag);
          },
        ),
        for (final entry in itemBindings.entries)
          KurumiContextMenuTile(
            title: entry.key,
            onTap: entry.value,
          ),
      ],
      child: child,
    );
  }
}

mixin TagContextMenuItemsMixin {
  Widget copyButton(BuildContext context, String tag) => KurumiContextMenuTile(
    title: context.t.tags.actions.copy_single,
    onTap: () {
      AppClipboard.copyAndToast(
        context,
        tag,
        message: context.t.generic.copied,
      );
    },
  );

  Widget searchButton(WidgetRef ref, String tag) => KurumiContextMenuTile(
    title: ref.context.t.tags.actions.search_single,
    onTap: () {
      goToSearchPage(ref, tag: tag);
    },
  );
}
