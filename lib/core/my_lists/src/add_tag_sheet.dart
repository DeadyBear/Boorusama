// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'list_favorites.dart';
import 'my_lists.dart';
import 'name_dialog.dart';
import 'title_names.dart';

/// Offers to put a tag of a post in one of the user's lists.
Future<void> showAddTagSheet(BuildContext context, String tag) =>
    Kurumi.showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddTagSheet(tag: normalizeTag(tag)),
    );

class AddTagSheet extends ConsumerWidget {
  const AddTagSheet({required this.tag, super.key});

  final String tag;

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final t = context.t.my_lists;
    final notifier = ref.read(myListsProvider.notifier);
    final filter = ref.read(myListsFilterProvider.notifier);
    final name = await showListNameDialog(
      context,
      title: t.new_list,
      action: t.create,
    );
    if (name == null) return;

    final id = (await notifier.create(name)).id;
    await notifier.importTags(id, [tag]);
    await filter.select(id, selected: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;
    final lists = ref.watch(myListsProvider);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  tag.replaceAll('_', ' '),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final list in lists.lists)
                if (list.counted.any((e) => e.tags?.contains(tag) ?? false))
                  ListTile(
                    enabled: false,
                    leading: const KurumiIcon(KurumiIcons.check),
                    title: Text(list.name),
                    subtitle: Text(t.has_tag),
                  )
                else
                  ListTile(
                    leading: const KurumiIcon(KurumiIcons.add),
                    title: Text(list.name),
                    onTap: () => unawaited(
                      ref.read(myListsProvider.notifier).importTags(
                        list.id,
                        [tag],
                      ),
                    ),
                  ),
              ListTile(
                leading: const KurumiIcon(KurumiIcons.add),
                title: Text(t.new_list),
                onTap: () => unawaited(_create(context, ref)),
              ),
              const Divider(),
              for (final kind in FavoriteKind.values)
                CheckboxListTile(
                  title: Text(switch (kind) {
                    FavoriteKind.titles => t.favorites.titles,
                    FavoriteKind.characters => t.favorites.characters,
                  }),
                  value: ref.watch(isListFavoriteProvider((kind, tag))),
                  onChanged: (value) => unawaited(
                    ref
                        .read(listFavoritesProvider.notifier)
                        .set(
                          kind,
                          kind == FavoriteKind.titles
                              ? ListFavorite.ofTitleTag(tag, lists)
                              : ListFavorite.character(tag),
                          isFavorite: value ?? false,
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
