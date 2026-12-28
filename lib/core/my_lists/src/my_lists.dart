// Dart imports:
import 'dart:convert';
import 'dart:math';

// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../multi_search/types.dart';
import 'title_names.dart';

const kMyListsKey = 'my_lists';
const kMyListsFilterKey = 'my_lists_filter';

/// An anime, a game or anything else that has tags of its own.
class ListTitle extends Equatable {
  const ListTitle(this.name, {this.tags, this.enabled = true});

  final String name;

  /// Images with any of these belong to it. Null until they were looked for,
  /// and empty if none were found.
  final List<String>? tags;
  final bool enabled;

  String get key => titleKey(name);
  bool get isPending => tags == null;
  bool get needsTag => tags?.isEmpty ?? false;

  ListTitle copyWith({List<String>? tags, bool? enabled}) => ListTitle(
    name,
    tags: tags ?? this.tags,
    enabled: enabled ?? this.enabled,
  );

  @override
  List<Object?> get props => [name, tags, enabled];
}

class MyList extends Equatable {
  const MyList({required this.id, required this.name, this.titles = const []});

  final int id;
  final String name;
  final List<ListTitle> titles;

  int get missing => titles.where((e) => e.needsTag).length;

  MyList copyWith({String? name, List<ListTitle>? titles}) => MyList(
    id: id,
    name: name ?? this.name,
    titles: titles ?? this.titles,
  );

  @override
  List<Object?> get props => [id, name, titles];
}

class MyLists extends Equatable {
  const MyLists({this.lists = const [], this.known = const {}});

  final List<MyList> lists;

  /// Tags of titles by key, also of removed ones, so they aren't looked for
  /// twice.
  final Map<String, List<String>> known;

  MyList? byId(int id) => lists.firstWhereOrNull((e) => e.id == id);

  /// Titles that still have to be looked for, by key.
  Map<String, String> get pending => {
    for (final list in lists)
      for (final title in list.titles)
        if (title.isPending) title.key: title.name,
  };

  @override
  List<Object?> get props => [lists, known];
}

final myListsProvider = NotifierProvider<MyListsNotifier, MyLists>(
  MyListsNotifier.new,
);

class MyListsNotifier extends Notifier<MyLists> {
  @override
  MyLists build() => _decode(ref.watch(miscDataStoreProvider).get(kMyListsKey));

  Future<MyList> create(String name) async {
    final list = MyList(
      id: state.lists.map((e) => e.id).fold(0, max) + 1,
      name: name,
    );
    await _save(lists: [...state.lists, list]);
    return list;
  }

  Future<void> rename(int id, String name) =>
      _update(id, (list) => list.copyWith(name: name));

  Future<void> delete(int id) =>
      _save(lists: state.lists.where((e) => e.id != id).toList());

  /// Adds the titles the list doesn't have yet, and returns how many.
  Future<int> addTitles(int id, Iterable<String> names) async {
    final list = state.byId(id);
    if (list == null) return 0;

    final keys = {for (final title in list.titles) title.key};
    final added = [
      for (final name in names)
        if (keys.add(titleKey(name)))
          ListTitle(name, tags: state.known[titleKey(name)]),
    ];
    if (added.isNotEmpty) {
      await _update(
        id,
        (list) => list.copyWith(titles: [...list.titles, ...added]),
      );
    }
    return added.length;
  }

  Future<void> removeTitle(int id, String key) => _update(
    id,
    (list) => list.copyWith(
      titles: list.titles.where((e) => e.key != key).toList(),
    ),
  );

  Future<void> setEnabled(int id, String key, {required bool enabled}) =>
      _update(
        id,
        (list) => list.copyWith(
          titles: [
            for (final title in list.titles)
              title.key == key ? title.copyWith(enabled: enabled) : title,
          ],
        ),
      );

  /// Changes the tags of a title in every list.
  Future<void> setTags(String key, Iterable<String> tags) =>
      _setTags({key: tags.map(normalizeTag).toSet().toList()});

  /// Takes over what was found, unless the user was faster.
  Future<void> setFound(Map<String, List<String>> found) =>
      _setTags(found, onlyPending: true);

  Future<void> _setTags(
    Map<String, List<String>> tags, {
    bool onlyPending = false,
  }) => _save(
    known: {
      for (final MapEntry(:key, :value) in state.known.entries)
        if (onlyPending || !tags.containsKey(key)) key: value,
      for (final MapEntry(:key, :value) in tags.entries)
        // Titles without a tag are looked for again when they come back.
        if (value.isNotEmpty && !(onlyPending && state.known.containsKey(key)))
          key: value,
    },
    lists: [
      for (final list in state.lists)
        list.copyWith(
          titles: [
            for (final title in list.titles)
              switch (tags[title.key]) {
                final found? when !onlyPending || title.isPending =>
                  title.copyWith(tags: found),
                _ => title,
              },
          ],
        ),
    ],
  );

  /// Looks again for the titles of a list that have no tag.
  Future<void> retryMissing(int id) => _update(
    id,
    (list) => list.copyWith(
      titles: [
        for (final title in list.titles)
          title.needsTag
              ? ListTitle(title.name, enabled: title.enabled)
              : title,
      ],
    ),
  );

  Future<void> _update(int id, MyList Function(MyList list) update) => _save(
    lists: [
      for (final list in state.lists) list.id == id ? update(list) : list,
    ],
  );

  Future<void> _save({
    required List<MyList> lists,
    Map<String, List<String>>? known,
  }) {
    state = MyLists(lists: lists, known: known ?? state.known);
    return ref
        .read(miscDataStoreProvider)
        .put(
          kMyListsKey,
          jsonEncode({
            'lists': [
              for (final list in state.lists)
                {
                  'id': list.id,
                  'name': list.name,
                  'titles': [
                    for (final title in list.titles)
                      {
                        'name': title.name,
                        'tags': ?title.tags,
                        if (!title.enabled) 'enabled': false,
                      },
                  ],
                },
            ],
            'known': state.known,
          }),
        );
  }

  MyLists _decode(String? value) {
    if (value == null) return const MyLists();

    try {
      return switch (jsonDecode(value)) {
        {'lists': final List lists} && final Map json => MyLists(
          lists: [
            for (final list in lists)
              if (list case {
                'id': final int id,
                'name': final String name,
                'titles': final List titles,
              })
                MyList(
                  id: id,
                  name: name,
                  titles: [
                    for (final title in titles)
                      if (title case {'name': final String name})
                        ListTitle(
                          name,
                          tags: _decodeTags(title['tags']),
                          enabled: title['enabled'] != false,
                        ),
                  ],
                ),
          ],
          known: {
            if (json['known'] case final Map known)
              for (final MapEntry(:key, :value) in known.entries)
                if (key is String) key: ?_decodeTags(value),
          },
        ),
        _ => const MyLists(),
      };
    } on FormatException {
      return const MyLists();
    }
  }
}

List<String>? _decodeTags(Object? value) =>
    value is List ? value.whereType<String>().toList() : null;

class MyListsFilter extends Equatable {
  const MyListsFilter({this.enabled = false, this.selected = const {}});

  final bool enabled;

  /// Lists that the button shows the images of.
  final Set<int> selected;

  @override
  List<Object?> get props => [enabled, selected];
}

final myListsFilterProvider =
    NotifierProvider<MyListsFilterNotifier, MyListsFilter>(
      MyListsFilterNotifier.new,
    );

class MyListsFilterNotifier extends Notifier<MyListsFilter> {
  @override
  MyListsFilter build() {
    final saved = ref.watch(miscDataStoreProvider).get(kMyListsFilterKey);
    if (saved == null) return const MyListsFilter();

    try {
      return switch (jsonDecode(saved)) {
        {'enabled': final bool enabled, 'selected': final List selected} =>
          MyListsFilter(
            enabled: enabled,
            selected: selected.whereType<int>().toSet(),
          ),
        _ => const MyListsFilter(),
      };
    } on FormatException {
      return const MyListsFilter();
    }
  }

  Future<void> setEnabled({required bool enabled}) =>
      _save(MyListsFilter(enabled: enabled, selected: state.selected));

  Future<void> select(int id, {required bool selected}) => _save(
    MyListsFilter(
      enabled: state.enabled,
      selected: {
        for (final e in state.selected)
          if (e != id) e,
        if (selected) id,
      },
    ),
  );

  Future<void> _save(MyListsFilter filter) {
    state = filter;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kMyListsFilterKey,
          jsonEncode({
            'enabled': filter.enabled,
            'selected': filter.selected.toList(),
          }),
        );
  }
}

/// Tags of the chosen lists, however any site writes them.
final chosenListTagsProvider = Provider<Set<String>>((ref) {
  final selected = ref.watch(myListsFilterProvider.select((e) => e.selected));
  final lists = ref.watch(myListsProvider.select((e) => e.lists));
  final tags = {
    for (final list in lists)
      if (selected.contains(list.id))
        for (final title in list.titles)
          if (title.enabled) ...?title.tags,
  };
  if (tags.isEmpty) return const {};

  final tagNames = ref.watch(
    translationSettingsProvider.select((e) => e.tagNames),
  );
  return {
    ...tags,
    for (final names in tagNames)
      if (names.values.any((e) => tags.contains(normalizeTag(e))))
        ...names.values.map(normalizeTag),
  };
});

/// Tags a listed post needs one of. Null if every post is listed.
final wantedListTagsProvider = Provider<Set<String>?>((ref) {
  if (!ref.watch(myListsFilterProvider.select((e) => e.enabled))) return null;

  final tags = ref.watch(chosenListTagsProvider);
  // An empty list would only look broken.
  return tags.isEmpty ? null : tags;
});
