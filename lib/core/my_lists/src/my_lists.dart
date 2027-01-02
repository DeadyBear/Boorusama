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

/// Goes up when more titles can be matched, to look again for those that
/// weren't.
const _kMatching = 3;

/// From here on, movies and the like find the tag of their series.
const _kMoviesMatched = 2;

/// From here on, songs aren't taken for a game or an anime.
const _kSongsToldApart = 3;

/// An anime, a game or anything else that has tags of its own.
class ListTitle extends Equatable {
  const ListTitle(
    this.name, {
    this.tags,
    this.enabled = true,
    this.otherNames = const [],
    this.source,
    this.sourceId,
    this.status,
    this.isMusic,
    this.cover,
  });

  final String name;

  /// Images with any of these belong to it. Null until they were looked for,
  /// and empty if none were found.
  final List<String>? tags;
  final bool enabled;

  /// The same title in other languages.
  final List<String> otherNames;

  /// The [ListSource.key] it comes from. Null if the user added it.
  final String? source;

  /// Its ID on the site it comes from.
  final String? sourceId;
  final AnimeStatus? status;

  /// Whether it's a music video, which AniList and MyAnimeList have too. Null
  /// if that was never asked.
  final bool? isMusic;

  /// Address of its cover on the site it comes from.
  final String? cover;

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
    source: source,
    sourceId: sourceId,
    status: status,
    isMusic: isMusic,
    cover: cover,
  );

  ListTitle movedTo(ListSource source) => ListTitle(
    name,
    tags: tags,
    enabled: enabled,
    otherNames: otherNames,
    source: source.key,
    sourceId: sourceId,
    status: status,
    isMusic: isMusic,
    cover: cover,
  );

  @override
  List<Object?> get props => [
    name,
    tags,
    enabled,
    otherNames,
    source,
    sourceId,
    status,
    isMusic,
    cover,
  ];
}

/// Where to read about a title: its own page if the site it comes from is
/// known, and a search for it on AniList otherwise.
List<({ListService service, Uri uri, bool exact})> pagesOf(ListTitle title) {
  final service = ListService.byName(title.source?.split(':').first);
  final id = title.sourceId;

  return [
    if (service != null && id != null)
      (
        service: service,
        uri: Uri.https(switch (service) {
          ListService.anilist => 'anilist.co',
          ListService.mal => 'myanimelist.net',
        }, '/anime/$id'),
        exact: true,
      ),
    if (service != ListService.anilist || id == null)
      (
        service: ListService.anilist,
        uri: Uri.parse(
          'https://anilist.co/search/anime'
          '?search=${Uri.encodeComponent(title.name)}',
        ),
        exact: false,
      ),
  ];
}

/// Goes up when more is read from the sites, so lists are updated for it.
const kListVersion = 2;

/// The list of a user on another site.
class ListSource extends Equatable {
  const ListSource({
    required this.service,
    required this.user,
    required this.statuses,
    this.updatedAt,
    this.version = kListVersion,
  });

  final ListService service;
  final String user;

  /// Only titles with these count.
  final Set<AnimeStatus> statuses;
  final DateTime? updatedAt;

  /// The [kListVersion] when it was read.
  final int version;

  /// Tells it apart from the other sources of a list.
  String get key => '${service.name}:${user.toLowerCase()}';

  @override
  List<Object?> get props => [service, user, statuses, updatedAt, version];
}

class MyList extends Equatable {
  MyList({
    required this.id,
    required this.name,
    this.titles = const [],
    this.sources = const [],
    this.compact = false,
  });

  final int id;
  final String name;

  /// Also has those that don't count, so they are there when they do. Sorted
  /// like [sources], after those the user added.
  final List<ListTitle> titles;

  /// Where titles come from, besides the user. More than one if lists were
  /// merged.
  final List<ListSource> sources;

  /// Whether titles of the same series are shown as one.
  final bool compact;

  /// The titles the user wants to see. Those that several sources have are
  /// there once.
  late final counted = _count();

  List<ListTitle> _count() {
    final statuses = {
      for (final source in sources) source.key: source.statuses,
    };
    final owners = <String, String?>{};
    final counted = <ListTitle>[];
    for (final title in titles) {
      final wanted = statuses[title.source];
      if (wanted != null && !wanted.contains(title.status)) continue;

      if (sources.isNotEmpty) {
        final keys = {title.key, ...title.otherNames.map(titleKey)};
        // Seasons on one site may share a name.
        if (keys.any(
          (e) => owners.containsKey(e) && owners[e] != title.source,
        )) {
          continue;
        }
        for (final key in keys) {
          owners[key] = title.source;
        }
      }
      counted.add(title);
    }
    return counted;
  }

  int get missing => counted.where((e) => e.needsTag).length;

  /// How many entries the list shows.
  int get length => compact ? groupTitles(counted).length : counted.length;

  MyList copyWith({
    String? name,
    List<ListTitle>? titles,
    List<ListSource>? sources,
    bool? compact,
  }) => MyList(
    id: id,
    name: name ?? this.name,
    titles: titles ?? this.titles,
    sources: sources ?? this.sources,
    compact: compact ?? this.compact,
  );

  @override
  List<Object?> get props => [id, name, titles, sources, compact];
}

/// Puts titles with the same main tag together, such as the seasons of an
/// anime. The first tag is the main one: others may be another name of it that
/// not every season was found by.
List<List<ListTitle>> groupTitles(Iterable<ListTitle> titles) {
  final groups = <List<ListTitle>>[];
  final byTag = <String, List<ListTitle>>{};
  for (final title in titles) {
    final tag = title.tags?.firstOrNull;
    if (byTag[tag] case final group?) {
      group.add(title);
      continue;
    }
    final group = [title];
    groups.add(group);
    if (tag != null) byTag[tag] = group;
  }
  return groups;
}

class MyLists extends Equatable {
  const MyLists({this.lists = const [], this.known = const {}});

  final List<MyList> lists;

  /// Tags of titles by key, also of removed ones, so they aren't looked for
  /// twice.
  final Map<String, List<String>> known;

  MyList? byId(int id) => lists.firstWhereOrNull((e) => e.id == id);

  /// Titles that still have to be looked for, by key.
  Map<String, ({List<String> names, bool isMusic})> get pending => {
    for (final list in lists)
      for (final title in list.counted)
        if (title.isPending)
          title.key: (
            names: [title.name, ...title.otherNames],
            isMusic: title.isMusic ?? false,
          ),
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
      sources: [?source],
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

    final keys = {for (final title in list.counted) title.key};
    final added = [
      for (final name in names)
        if (keys.add(titleKey(name)))
          ListTitle(name, tags: state.known[titleKey(name)]),
    ];
    if (added.isNotEmpty) {
      await _update(
        id,
        (list) => list.copyWith(
          titles: _sorted([...list.titles, ...added], list.sources),
        ),
      );
    }
    return added.length;
  }

  /// Adds a title for every tag the list doesn't have yet, without looking
  /// anything up, and returns how many tags are new.
  Future<int> importTags(int id, Iterable<String> tags) async {
    final list = state.byId(id);
    if (list == null) return 0;

    final known = {for (final title in list.counted) ...?title.tags};
    final titles = {for (final title in list.counted) title.key: title};
    final changed = <String, List<String>>{};
    final added = <String, ListTitle>{};
    var count = 0;
    for (final tag in tags) {
      if (!known.add(tag)) continue;
      count++;

      var name = tag.replaceAll('_', ' ').trim();
      // Two things with the same name, such as `catherine_(game)` and a
      // character, stay apart.
      final same = added[titleKey(name)] ?? titles[titleKey(name)];
      if (same?.tags?.isNotEmpty ?? false) {
        name = name.replaceAll(RegExp('[()]'), '');
      }
      final key = titleKey(name);
      if (added[key] case final title?) {
        added[key] = title.copyWith(tags: [...?title.tags, tag]);
      } else if (titles[key] case final title?) {
        changed[key] = [...?changed[key] ?? title.tags, tag];
      } else {
        added[key] = ListTitle(name, tags: [tag]);
      }
    }
    if (count > 0) {
      await _update(
        id,
        (list) => list.copyWith(
          titles: _sorted([
            for (final title in list.titles)
              title.copyWith(tags: changed[title.key]),
            ...added.values,
          ], list.sources),
        ),
      );
    }
    return count;
  }

  Future<void> setCompact(int id, {required bool compact}) =>
      _update(id, (list) => list.copyWith(compact: compact));

  /// Changes a source of a list, given by the key it had.
  Future<void> setSource(int id, String key, ListSource source) =>
      _update(id, (list) {
        // The list may have the new one already.
        final exists =
            key != source.key && list.sources.any((e) => e.key == source.key);

        return list.copyWith(
          sources: [
            for (final e in list.sources)
              if (e.key != key) e else if (!exists) source,
          ],
          titles: [
            for (final title in list.titles)
              if (title.source != key)
                title
              else if (!exists)
                title.movedTo(source),
          ],
        );
      });

  /// Takes over what is on the site of a list. Keeps the tags and switches of
  /// titles that were there before, and those from elsewhere.
  Future<void> takeOver(
    int id,
    String key,
    List<ListedAnime> anime,
  ) => _update(id, (list) {
    final source = list.sources.firstWhereOrNull((e) => e.key == key);
    // The user connected someone else's list meanwhile.
    if (source == null) return list;

    final old = {
      for (final title in list.titles)
        if (title.source == key) title.sourceId: title,
    };
    final keys = <String>{};

    return list.copyWith(
      sources: [
        for (final e in list.sources)
          if (e.key != key)
            e
          else
            ListSource(
              service: e.service,
              user: e.user,
              statuses: e.statuses,
              updatedAt: DateTime.now(),
            ),
      ],
      titles: _sorted([
        ...list.titles.where((e) => e.source != key),
        // Of two with the same name, the one further along stays.
        for (final e in anime.sortedBy<num>((e) => e.status.index))
          if (keys.add(titleKey(e.name)))
            ListTitle(
              e.name,
              otherNames: e.otherNames,
              source: key,
              sourceId: e.id,
              status: e.status,
              isMusic: e.isMusic,
              cover: e.cover,
              enabled: old[e.id]?.enabled ?? true,
              tags: _tagsOf(e, old[e.id]),
            ),
      ], list.sources),
    );
  });

  List<String>? _tagsOf(ListedAnime anime, ListTitle? old) {
    if (old?.tags case final tags?) {
      // Songs were found for anything before music was told apart.
      return old?.isMusic == null && !anime.isMusic
          ? withoutSongs(anime.name, tags)
          : tags;
    }
    return [
      anime.name,
      ...anime.otherNames,
    ].map((name) => state.known[titleKey(name)]).nonNulls.firstOrNull;
  }

  /// Moves everything in [other] to [id], which goes on updating from the
  /// sites of both.
  Future<void> merge(int id, int other, {required String name}) async {
    final from = state.byId(other);
    final into = state.byId(id);
    if (from == null || into == null || id == other) return;

    final sourceKeys = {for (final e in into.sources) e.key};
    final ownKeys = {
      for (final title in into.titles)
        if (title.source == null) title.key,
    };
    final sources = [
      ...into.sources,
      ...from.sources.where((e) => !sourceKeys.contains(e.key)),
    ];
    final merged = into.copyWith(
      name: name,
      sources: sources,
      titles: _sorted([
        ...into.titles,
        for (final title in from.titles)
          if (title.source == null
              ? !ownKeys.contains(title.key)
              : !sourceKeys.contains(title.source))
            title,
      ], sources),
    );
    await _save(
      lists: [
        for (final list in state.lists)
          if (list.id == id) merged else if (list.id != other) list,
      ],
    );
  }

  /// Keeps the order the same after every update, as it decides which one of
  /// two sources a title is shown from.
  List<ListTitle> _sorted(List<ListTitle> titles, List<ListSource> sources) => [
    for (final key in [null, for (final source in sources) source.key])
      ...titles.where((e) => e.source == key),
  ];

  Future<void> removeTitle(int id, String key) => _update(
    id,
    (list) => list.copyWith(
      titles: list.titles
          .where((e) => e.key != key || e.source != null)
          .toList(),
    ),
  );

  Future<void> setEnabled(int id, Set<String> keys, {required bool enabled}) =>
      _update(
        id,
        (list) => list.copyWith(
          titles: [
            for (final title in list.titles)
              keys.contains(title.key)
                  ? title.copyWith(enabled: enabled)
                  : title,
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
            'matching': _kMatching,
            'lists': [
              for (final list in state.lists)
                {
                  'id': list.id,
                  'name': list.name,
                  if (list.compact) 'compact': true,
                  if (list.sources.isNotEmpty)
                    'sources': [
                      for (final source in list.sources)
                        {
                          'service': source.service.name,
                          'user': source.user,
                          'statuses': [for (final e in source.statuses) e.name],
                          'updatedAt': ?source.updatedAt?.toIso8601String(),
                          'version': source.version,
                        },
                    ],
                  'titles': [
                    for (final title in list.titles)
                      {
                        'name': title.name,
                        'tags': ?title.tags,
                        if (!title.enabled) 'enabled': false,
                        if (title.otherNames.isNotEmpty)
                          'otherNames': title.otherNames,
                        'source': ?title.source,
                        'id': ?title.sourceId,
                        'status': ?title.status?.name,
                        'music': ?title.isMusic,
                        'cover': ?title.cover,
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
        {'lists': final List lists} && final Map json => _decodeLists(
          lists,
          json,
        ),
        _ => const MyLists(),
      };
    } on FormatException {
      return const MyLists();
    }
  }
}

MyLists _decodeLists(List<Object?> lists, Map<Object?, Object?> json) {
  final matching = switch (json['matching']) {
    final int version => version,
    _ => 1,
  };
  return MyLists(
    lists: [
      for (final list in lists) ?_decodeList(list, matching: matching),
    ],
    known: {
      if (json['known'] case final Map known)
        for (final MapEntry(:key, :value) in known.entries)
          if (key is String)
            key: ?matching < _kSongsToldApart
                ? withoutSongs('', _decodeTags(value))
                : _decodeTags(value),
    },
  );
}

List<String>? _decodeTags(Object? value) =>
    value is List ? value.whereType<String>().toList() : null;

MyList? _decodeList(Object? json, {required int matching}) {
  if (json case {
    'id': final int id,
    'name': final String name,
    'titles': final List titles,
  }) {
    final sources = [
      for (final source in switch (json['sources']) {
        final List sources => sources,
        // Before lists could be merged, there was only one.
        _ => [json['source']],
      })
        ?_decodeSource(source),
    ];
    return MyList(
      id: id,
      name: name,
      compact: json['compact'] == true,
      sources: sources,
      titles: [
        for (final title in titles)
          if (title case {'name': final String name})
            ListTitle(
              name,
              tags: switch (_decodeTags(title['tags'])) {
                [] when matching < _kMoviesMatched => null,
                // Those of other sites wait for an update, which tells whether
                // they are music.
                final tags
                    when matching < _kSongsToldApart && title['id'] == null =>
                  withoutSongs(name, tags),
                final tags => tags,
              },
              enabled: title['enabled'] != false,
              otherNames: _decodeTags(title['otherNames']) ?? const [],
              source: switch (title['source']) {
                final String source => source,
                _ => title['id'] == null ? null : sources.firstOrNull?.key,
              },
              sourceId: switch (title['id']) {
                final String id => id,
                _ => null,
              },
              status: AnimeStatus.byName(title['status']),
              cover: switch (title['cover']) {
                final String cover => cover,
                _ => null,
              },
              isMusic: switch (title['music']) {
                final bool music => music,
                _ => null,
              },
            ),
      ],
    );
  }
  return null;
}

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
      version: switch (value['version']) {
        final int version => version,
        _ => 1,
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
