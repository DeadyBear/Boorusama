// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../search/search/widgets.dart';
import '../../tags/metatag/providers.dart';
import '../../tags/metatag/types.dart';
import '../../tags/metatag/widgets.dart';
import 'multi_search_sites.dart';

const kMultiSearchMetatagsKey = 'multi_search_metatags';

typedef SiteMetatags = ({BooruConfig site, MetatagCatalog catalog});

/// The metatags of the selected sites.
final multiSearchCatalogsProvider = Provider<List<SiteMetatags>>(
  (ref) => [
    for (final site in ref.watch(multiSearchSitesProvider))
      if (ref.watch(metatagCatalogProvider(site.auth)) case final catalog?)
        (site: site, catalog: catalog),
  ],
);

/// All metatags of the selected sites, described with the sites that know them
/// when some don't.
final multiSearchMetatagsProvider = Provider<List<Metatag>>((ref) {
  final catalogs = ref.watch(multiSearchCatalogsProvider);
  final siteCount = ref.watch(multiSearchSitesProvider).length;
  final tags = <String, Metatag>{};
  final sites = <String, Set<int>>{};
  final names = <String, Set<String>>{};

  for (final (:site, :catalog) in catalogs) {
    for (final tag in catalog.metatags) {
      tags.putIfAbsent(tag.name, () => tag);
      for (final name in tag.names) {
        (sites[name] ??= {}).add(site.id);
        (names[name] ??= {}).add(site.name);
      }
    }
  }

  return [
    for (final tag in tags.values)
      if (sites[tag.name]!.length == siteCount)
        tag
      else
        Metatag(
          name: tag.name,
          description: [
            names[tag.name]!.join(', '),
            if (tag.description.isNotEmpty) tag.description,
          ].join(' · '),
          example: tag.example,
          group: tag.group,
          aliases: tag.aliases,
          value: tag.value,
        ),
  ];
});

typedef MetatagEdits = ({List<String> added, Set<String> removed});

final multiSearchMetatagEditsProvider =
    NotifierProvider<MetatagEditsNotifier, MetatagEdits>(
      MetatagEditsNotifier.new,
    );

/// Metatags offered above the favorites: the defaults of the selected sites,
/// with the user's changes.
final multiSearchPinnedMetatagsProvider = Provider<List<String>>((ref) {
  final edits = ref.watch(multiSearchMetatagEditsProvider);
  final catalogs = ref.watch(multiSearchCatalogsProvider);
  final known = {
    for (final (site: _, :catalog) in catalogs)
      for (final tag in catalog.metatags) ...tag.names,
  };

  return {
    for (final (site: _, :catalog) in catalogs) ...catalog.defaults,
    ...edits.added.where(known.contains),
  }.where((e) => !edits.removed.contains(e)).toList();
});

class MetatagEditsNotifier extends Notifier<MetatagEdits> {
  @override
  MetatagEdits build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kMultiSearchMetatagsKey));

  Future<void> add(String tag) => _save((
    added: {...state.added, tag}.toList(),
    removed: {...state.removed}..remove(tag),
  ));

  Future<void> remove(String tag) => _save((
    added: [
      for (final e in state.added)
        if (e != tag) e,
    ],
    removed: {...state.removed, tag},
  ));

  Future<void> _save(MetatagEdits edits) {
    state = edits;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kMultiSearchMetatagsKey,
          jsonEncode({
            'added': edits.added,
            'removed': edits.removed.toList(),
          }),
        );
  }

  MetatagEdits _decode(String? value) {
    const none = (added: <String>[], removed: <String>{});
    if (value == null) return none;

    try {
      return switch (jsonDecode(value)) {
        {'added': final List added, 'removed': final List removed} => (
          added: added.whereType<String>().toList(),
          removed: removed.whereType<String>().toSet(),
        ),
        _ => none,
      };
    } on FormatException {
      return none;
    }
  }
}

class MultiSearchMetatagsSection extends ConsumerWidget {
  const MultiSearchMetatagsSection({required this.onOptionTap, super.key});

  final ValueChanged<String> onOptionTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.watch(multiSearchMetatagEditsProvider.notifier);
    final metatags = ref.watch(multiSearchMetatagsProvider);

    return MetatagsSection(
      onOptionTap: onOptionTap,
      pageBuilder: (context, selected, onSelected) => _MetatagPage(
        metatags: metatags,
        selected: selected,
        onSelected: onSelected,
      ),
      userMetatags: ref.watch(multiSearchPinnedMetatagsProvider),
      onUserMetatagDeleted: notifier.remove,
      onUserMetatagAdded: (tag) => notifier.add(tag.name),
    );
  }
}

class _MetatagPage extends StatefulWidget {
  const _MetatagPage({
    required this.metatags,
    required this.selected,
    required this.onSelected,
  });

  final List<Metatag> metatags;
  final Set<String> selected;
  final ValueChanged<Metatag> onSelected;

  @override
  State<_MetatagPage> createState() => _MetatagPageState();
}

class _MetatagPageState extends State<_MetatagPage> {
  late var _picker = MetatagPickerState.initial(widget.metatags);

  @override
  Widget build(BuildContext context) => MetatagPageScaffold(
    onQueryChanged: (value) =>
        setState(() => _picker = _picker.withQuery(value)),
    filters: MetatagFilterChips(
      picker: _picker,
      onChanged: (filter) =>
          setState(() => _picker = _picker.withFilter(filter)),
    ),
    body: MetatagSectionList(
      picker: _picker,
      selected: widget.selected,
      onSelected: (tag) {
        Navigator.of(context).pop();
        widget.onSelected(tag);
      },
    ),
  );
}
