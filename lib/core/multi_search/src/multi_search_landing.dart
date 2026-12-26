// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../search/histories/providers.dart';
import '../../search/histories/routes.dart';
import '../../search/histories/types.dart';
import '../../search/histories/widgets.dart';
import '../../search/options/types.dart';
import '../../search/queries/providers.dart';
import '../../search/saved/providers.dart';
import '../../search/saved/types.dart';
import '../../search/search/widgets.dart';
import '../../search/search/src/widgets/favorite_tags_section.dart';
import '../../search/selected_tags/types.dart';
import 'multi_search_metatags.dart';
import 'multi_search_query.dart';
import 'multi_search_sites.dart';

/// Metatags, favorite searches and history, shown while there is no tag being
/// typed.
class MultiSearchLanding extends ConsumerWidget {
  const MultiSearchLanding({
    required this.onMetatagTap,
    required this.onTagsAdded,
    super.key,
    this.notice,
  });

  final Widget? notice;
  final ValueChanged<String> onMetatagTap;
  final ValueChanged<List<String>> onTagsAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SearchLandingView(
    reverse: false,
    disableAnimation: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    child: DefaultSearchLandingChildren(
      reverse: false,
      notice: notice,
      children: [
        MultiSearchMetatagsSection(onOptionTap: onMetatagTap),
        _Favorites(onTagsAdded: onTagsAdded),
        _History(onTagsAdded: onTagsAdded),
      ],
    ),
  );
}

class _Favorites extends ConsumerWidget {
  const _Favorites({required this.onTagsAdded});

  final ValueChanged<List<String>> onTagsAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = {
      for (final site in ref.watch(multiSearchSitesProvider))
        savedSearchSiteOf(site.url),
    };
    final searches = ref.watch(savedSearchesProvider).valueOrNull ?? const [];

    return FavoriteTagsSection(
      selectedLabel: ref.watch(
        miscDataProvider(kSearchSelectedFavoriteTagLabelKey),
      ),
      searches: [
        for (final search in searches)
          if (search.isEverywhere || sites.contains(search.siteUrl))
            // Search options only exist on some sites.
            search.copyWith(options: SearchOptionValues.empty),
      ],
      onTagTap: (search, _) => onTagsAdded(
        search.typed
            ? search.tags
            : toMultiSearchTags(
                search.tags,
                ref.read(queryLanguageByNameProvider(search.booruTypeName)),
              ),
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.onTagsAdded});

  final ValueChanged<List<String>> onTagsAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void select(SearchHistory history) => onTagsAdded(
      switch (history.queryType) {
        QueryType.list => toMultiSearchTags(
          history.queryAsList(),
          ref.read(queryLanguageByNameProvider(history.booruTypeName)),
        ),
        _ => [history.query],
      },
    );

    return ref
        .watch(searchHistoryProvider)
        .maybeWhen(
          error: (_, _) => const SearchHistoryError(),
          data: (state) => SearchHistorySection(
            foldable: true,
            showOptions: false,
            histories: state.histories.mergedFor('', ''),
            onHistoryTap: select,
            onFullHistoryRequested: () => goToSearchHistoryPage(
              context,
              onTap: (context, history) {
                Navigator.of(context).pop();
                select(history);
              },
            ),
          ),
          orElse: () => const SizedBox.shrink(),
        );
  }
}
