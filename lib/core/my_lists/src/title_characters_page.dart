// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/routes.dart';
import '../../tags/tag/types.dart';
import 'favorite_widgets.dart';
import 'list_favorites.dart';
import 'picture_settings_sheet.dart';
import 'picture_tile.dart';
import 'tag_picture.dart';
import 'title_matcher.dart';
import 'title_names.dart';

/// Characters of a series by its tag, the most drawn ones first. Null if the
/// user has no profile for a site that knows them.
final titleCharactersProvider = FutureProvider.family<List<FoundTag>?, String>(
  (ref, tag) => ref.watch(characterLookupProvider)?.call(tag),
);

class TitleCharactersPage extends ConsumerStatefulWidget {
  const TitleCharactersPage({required this.title, super.key});

  final ListFavorite title;

  @override
  ConsumerState<TitleCharactersPage> createState() =>
      _TitleCharactersPageState();
}

class _TitleCharactersPageState extends ConsumerState<TitleCharactersPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.characters;
    final tag = widget.title.tag;
    final characters = ref.watch(titleCharactersProvider(tag));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title.name),
        actions: [
          const ThumbnailViewButton(),
          const PictureSettingsButton(),
          FavoriteStarButton(kind: FavoriteKind.titles, favorite: widget.title),
          IconButton(
            tooltip: context.t.my_lists.search,
            onPressed: () => goToMultiSearchPage(ref, query: tag),
            icon: const KurumiIcon(KurumiIcons.searchWeb),
          ),
        ],
      ),
      body: switch (characters) {
        AsyncData(value: null) => _Message(text: t.no_site),
        AsyncData(value: []) => _Message(text: t.none),
        AsyncData(value: final found?) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: t.find,
                  prefixIcon: const KurumiIcon(KurumiIcons.search),
                ),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: _search,
                builder: (context, value, _) =>
                    _Characters(characters: found, query: value.text),
              ),
            ),
          ],
        ),
        AsyncError() when !characters.isLoading => _Message(
          text: t.failed,
          onRetry: () => ref.invalidate(titleCharactersProvider(tag)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Characters extends ConsumerWidget {
  const _Characters({required this.characters, required this.query});

  final List<FoundTag> characters;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = normalizeTag(query);
    final found = characters.where((e) => e.name.contains(text)).toList();

    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    if (ref.watch(thumbnailViewProvider)) {
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: kPictureTileWidth + 24,
          mainAxisExtent: kPictureTileHeight,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: found.length,
        itemBuilder: (context, index) => PictureTile(
          key: ValueKey(found[index].name),
          kind: FavoriteKind.characters,
          favorite: ListFavorite.character(found[index].name),
          onTap: () => goToMultiSearchPage(ref, query: found[index].name),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: found.length,
      itemBuilder: (context, index) {
        final (:name, alias: _, isSeries: _, :postCount) = found[index];
        final favorite = ListFavorite.character(name);

        return ListTile(
          key: ValueKey(name),
          leading: TagPicture.character(tag: name, size: 48),
          title: Text(favorite.name),
          subtitle: Text(
            context.t.my_lists.characters.posts(
              n: NumberFormat.compact().format(postCount),
            ),
          ),
          trailing: FavoriteStarButton(
            kind: FavoriteKind.characters,
            favorite: favorite,
          ),
          onTap: () => goToMultiSearchPage(ref, query: name),
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (onRetry != null)
            FilledButton(
              onPressed: onRetry,
              child: Text(context.t.generic.action.retry),
            ),
        ],
      ),
    ),
  );
}
