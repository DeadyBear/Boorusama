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
import 'list_service.dart';
import 'title_names.dart';

const kMyListsKey = 'my_lists';
const kMyListsFilterKey = 'my_lists_filter';

/// An anime, a game or anything else that has tags of its own.
class ListTitle extends Equatable {
  const ListTitle(
    this.name, {
    this.tags,
    this.enabled = true,
    this.otherNames = const [],
    this.sourceId,
    this.status,
  });

  final String name;

  /// Images with any of these belong to it. Null until they were looked for,
  /// and empty if none were found.
  final List<String>? tags;
  final bool enabled;

  /// The same title in other languages.
  final List<String> otherNames;

  /// Its ID on the site the list comes from. Null if the user added it.
  final String? sourceId;
  final AnimeStatus? status;

  String get key => titleKey(name);
  bool get isPending => tags == null;
  bool get needsTag => tags?.isEmpty ?? false;

  ListTitle copyWith({List<String>? tags, bool? enabled}) =>
      _with(tags ?? this.tags, enabled ?? this.enabled);

  ListTitle withoutTags() => _with(null, enabled);

  ListTitle _with(List<String>? tags, bool enabled) => ListTitle(
    name,
    tags: tags,
    enabled: enabled,
    otherNames: otherNames,
    sourceId: sourceId,
    status: status,
  );

  @override
  List<Object?> get props => [
    name,
    tags,
    enabled,
    otherNames,
    sourceId,
    status,
  ];
}

/// The list of a user on another site.
class ListSource extends Equatable {
  const ListSource({
    required this.service,
    required this.user,
    required this.statuses,
    this.updatedAt,
  });

  final ListService service;
  final String user;

  /// Only titles with these count.
  final Set<AnimeStatus> statuses;
  final DateTime? updatedAt;

  @override
  List<Object?> get props => [service, user, statuses, updatedAt];
}

class MyList extends Equatable {
  const MyList({
    required this.id,
    required this.name,
    this.titles = const [],
    this.source,
  });

  final int id;
  final String name;

  /// Also has those that don't count, so they are there when they do.
  final List<ListTitle> titles;

  /// Null if the user keeps the list in the app.
  final ListSource? source;

  /// The titles the user wants to see.
  List<ListTitle> get counted => switch (source) {
    null => titles,
    final source => [
      for (final title in titles)
        if (title.status == null || source.statuses.contains(title.status))
          title,
    ],
  };

  int get missing => counted.where((e) => e.needsTag).length;

  MyList copyWith({
    String? name,
    List<ListTitle>? titles,
    ListSource? source,
  }) => MyList(
    id: id,
    name: name ?? this.name,
    titles: titles ?? this.titles,
    source: source ?? this.source,
  );

  @override
  List<Object?> get props => [id, name, titles, source];
}

class MyLists extends Equatable {
  const MyLists({this.lists = const [], this.known = const {}});

  final List<MyList> lists;

  /// Tags of titles by key, also of removed ones, so they aren't looked for
  /// twice.
  final Map<String, List<String>> known;

  MyList? byId(int id) => lists.firstWhereOrNull((e) => e.id == id);

  /// Names of the titles that still have to be looked for, by key.
  Map<String, List<String>> get pending => {
    for (final list in lists)
      for (final title in list.counted)
        if (title.isPending) title.key: [title.name, ...title.otherNames],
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

  Future<MyList> create(String name, {ListSource? source}) async {
    final list = MyList(
      id: state.lists.map((e) => e.id).fold(0, max) + 1,
      name: name,
      source: source,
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

  Future<void> setSource(int id, ListSource source) =>
      _update(id, (list) => list.copyWith(source: source));

  /// Takes over what is on the site of a list. Keeps the tags and switches of
  /// titles that were there before, and those the user added.
  Future<void> takeOver(
    int id,
    ListSource source,
    List<ListedAnime> anime,
  ) => _update(id, (list) {
    // The user connected someone else's list meanwhile.
    if (list.source?.user != source.user) return list;

    final own = list.titles.where((e) => e.sourceId == null).toList();
    final old = {
      for (final title in list.titles) ?title.sourceId: title,
    };
    final keys = {for (final title in own) title.key};

    return list.copyWith(
      source: ListSource(
        service: source.service,
        user: source.user,
        // May have been changed meanwhile.
        statuses: list.source?.statuses ?? source.statuses,
        updatedAt: DateTime.now(),
      ),
      titles: [
        ...own,
        // Of two with the same name, the one further along stays.
        for (final e in anime.sortedBy<num>((e) => e.status.index))
          if (keys.add(titleKey(e.name)))
            ListTitle(
              e.name,
              otherNames: e.otherNames,
              sourceId: e.id,
              status: e.status,
              enabled: old[e.id]?.enabled ?? true,
              tags:
                  old[e.id]?.tags ??
                  [e.name, ...e.otherNames]
                      .map((name) => state.known[titleKey(name)])
                      .nonNulls
                      .firstOrNull,
            ),
      ],
    );
  });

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
          title.needsTag ? title.withoutTags() : title,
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
                  if (list.source case final source?)
                    'source': {
                      'service': source.service.name,
                      'user': source.user,
                      'statuses': [for (final e in source.statuses) e.name],
                      'updatedAt': ?source.updatedAt?.toIso8601String(),
                    },
                  'titles': [
                    for (final title in list.titles)
                      {
                        'name': title.name,
                        'tags': ?title.tags,
                        if (!title.enabled) 'enabled': false,
                        if (title.otherNames.isNotEmpty)
                          'otherNames': title.otherNames,
                        'id': ?title.sourceId,
                        'status': ?title.status?.name,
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
                  source: _decodeSource(list['source']),
                  titles: [
                    for (final title in titles)
                      if (title case {'name': final String name})
                        ListTitle(
                          name,
                          tags: _decodeTags(title['tags']),
                          enabled: title['enabled'] != false,
                          otherNames:
                              _decodeTags(title['otherNames']) ?? const [],
                          sourceId: switch (title['id']) {
                            final String id => id,
                            _ => null,
                          },
                          status: AnimeStatus.byName(title['status']),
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

ListSource? _decodeSource(Object? value) {
  if (value case {
    'service': final String name,
    'user': final String user,
    'statuses': final List statuses,
  }) {
    final service = ListService.byName(name);
    if (service == null) return null;

    return ListSource(
      service: service,
      user: user,
      statuses: statuses.map(AnimeStatus.byName).nonNulls.toSet(),
      updatedAt: switch (value['updatedAt']) {
        final String date => DateTime.tryParse(date),
        _ => null,
      },
    );
  }
  return null;
}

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
        for (final title in list.counted)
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
