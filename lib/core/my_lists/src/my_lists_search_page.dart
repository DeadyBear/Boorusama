// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../multi_search/routes.dart';
import '../../tags/tag/types.dart';
import 'favorite_widgets.dart';
import 'list_favorites.dart';
import 'my_lists.dart';
import 'routes.dart';
import 'tag_picture.dart';
import 'title_matcher.dart';
import 'title_names.dart';
import 'title_sheet.dart';

/// Leaves time to finish typing before a site is asked.
const _kPause = Duration(milliseconds: 500);
const _kMinLength = 3;

/// A title and the lists it's in.
typedef ListedTitle = ({
  ListTitle title,
  List<MyList> lists,
  Set<String> keys,
});

/// Every title of the user's lists once, with the names it can be found by.
final listedTitlesProvider = Provider<List<ListedTitle>>((ref) {
  final found = <String, ListedTitle>{};
  for (final list in ref.watch(myListsProvider.select((e) => e.lists))) {
    for (final title in list.counted) {
      final known = found[title.key];
      if (known != null) {
        if (!known.lists.contains(list)) known.lists.add(list);
        known.keys.addAll(title.otherNames.map(titleKey));
        continue;
      }
      found[title.key] = (
        title: title,
        lists: [list],
        keys: {
          title.key,
          ...title.otherNames.map(titleKey),
          ...?title.tags?.map(titleKey),
        },
      );
    }
  }
  return found.values.toList();
});

/// Those that have [text] in one of their names. They come first if a name
/// starts with it.
List<ListedTitle> titlesWith(String text, List<ListedTitle> titles) {
  final key = titleKey(text);
  if (key.isEmpty) return const [];

  final first = <ListedTitle>[];
  final others = <ListedTitle>[];
  for (final title in titles) {
    if (title.keys.any((e) => e.startsWith(key))) {
      first.add(title);
    } else if (title.keys.any((e) => e.contains(key))) {
      others.add(title);
    }
  }
  return [...first, ...others];
}

/// Characters by a part of their name, on the site that knows them.
final _charactersNamedProvider = FutureProvider.autoDispose
    .family<List<FoundTag>, String>((ref, name) async {
      final search = ref.watch(characterSearchProvider);
      return search == null ? const [] : await search(name);
    });

/// Finds titles and characters in everything the user has listed.
class MyListsSearchPage extends ConsumerStatefulWidget {
  const MyListsSearchPage({super.key});

  @override
  ConsumerState<MyListsSearchPage> createState() => _MyListsSearchPageState();
}

class _MyListsSearchPageState extends ConsumerState<MyListsSearchPage> {
  final _text = TextEditingController();
  Timer? _timer;

  /// What the site was asked for last.
  var _asked = '';

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _timer?.cancel();
    setState(() {});
    final name = value.trim();
    if (name.length < _kMinLength) {
      _asked = '';
      return;
    }
    _timer = Timer(_kPause, () => setState(() => _asked = name));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.find_all;
    final text = _text.text.trim();
    final titles = titlesWith(text, ref.watch(listedTitlesProvider));
    final favorites = ref.watch(listFavoritesProvider);
    final key = titleKey(text);
    List<ListFavorite> favoritesOf(FavoriteKind kind) => [
      if (key.isNotEmpty)
        for (final favorite in favorites[kind]!)
          if (titleKey(favorite.name).contains(key) ||
              favorite.tag.contains(normalizeTag(text)))
            favorite,
    ];
    final listed = {for (final e in titles) ...?e.title.tags};
    final otherTitles = [
      for (final favorite in favoritesOf(FavoriteKind.titles))
        if (!listed.contains(favorite.tag)) favorite,
    ];
    final characters = favoritesOf(FavoriteKind.characters);
    final known = {for (final favorite in characters) favorite.tag};
    final found = _asked.isEmpty
        ? null
        : ref.watch(_charactersNamedProvider(_asked));
    final others = [
      for (final tag in found?.valueOrNull ?? const <FoundTag>[])
        if (!known.contains(tag.name)) tag,
    ];
    final isWaiting =
        text.length >= _kMinLength &&
        (_asked != text || (found?.isLoading ?? false));

    final rows = <Widget>[
      if (titles.isNotEmpty || otherTitles.isNotEmpty) _Heading(t.titles),
      for (final title in titles) _TitleRow(found: title),
      for (final favorite in otherTitles)
        ListTile(
          key: ValueKey('title ${favorite.tag}'),
          leading: TagPicture.title(tag: favorite.tag, size: 48),
          title: Text(favorite.name),
          trailing: FavoriteStarButton(
            kind: FavoriteKind.titles,
            favorite: favorite,
          ),
          onTap: () => goToTitleCharactersPage(ref, favorite),
        ),
      if (characters.isNotEmpty || others.isNotEmpty) _Heading(t.characters),
      for (final favorite in characters) _CharacterRow(character: favorite),
      for (final tag in others)
        _CharacterRow(
          character: ListFavorite.character(tag.name),
          postCount: tag.postCount,
        ),
      if (isWaiting)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (found?.hasError ?? false)
        _Note(t.failed)
      else if (titles.isEmpty &&
          otherTitles.isEmpty &&
          characters.isEmpty &&
          others.isEmpty)
        _Note(text.isEmpty ? t.hint : t.none),
    ];

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          decoration: InputDecoration(hintText: t.title),
        ),
      ),
      body: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 16,
        ),
        itemCount: rows.length,
        itemBuilder: (_, index) => rows[index],
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.found});

  final ListedTitle found;

  @override
  Widget build(BuildContext context) => ListTile(
    key: ValueKey('listed ${found.title.key}'),
    leading: TagPicture.title(
      tag: found.title.tags?.firstOrNull,
      cover: found.title.cover,
      size: 48,
    ),
    title: Text(found.title.name),
    subtitle: Text(found.lists.map((e) => e.name).join(' · ')),
    onTap: () => unawaited(
      showTitleSheet(
        context,
        listId: found.lists.first.id,
        titleKey: found.title.key,
      ),
    ),
  );
}

class _CharacterRow extends ConsumerWidget {
  const _CharacterRow({required this.character, this.postCount});

  final ListFavorite character;
  final int? postCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    key: ValueKey('character ${character.tag}'),
    leading: TagPicture.character(tag: character.tag, size: 48),
    title: Text(character.name),
    subtitle: switch (postCount) {
      null => null,
      final count => Text(
        context.t.my_lists.characters.posts(
          n: NumberFormat.compact().format(count),
        ),
      ),
    },
    trailing: FavoriteStarButton(
      kind: FavoriteKind.characters,
      favorite: character,
    ),
    onTap: () => goToMultiSearchPage(ref, query: character.tag),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center),
  );
}
