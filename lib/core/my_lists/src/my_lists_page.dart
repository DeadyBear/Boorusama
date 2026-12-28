// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'my_lists.dart';
import 'name_dialog.dart';
import 'routes.dart';
import 'title_matcher.dart';

/// The user's lists, and which of them the button in listings uses.
class MyListsPage extends ConsumerStatefulWidget {
  const MyListsPage({super.key});

  @override
  ConsumerState<MyListsPage> createState() => _MyListsPageState();
}

class _MyListsPageState extends ConsumerState<MyListsPage> {
  @override
  void initState() {
    super.initState();
    // Goes on with what was cut off when the app was closed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(titleMatcherProvider.notifier).start());
    });
  }

  Future<void> _create() async {
    final t = context.t.my_lists;
    final name = await showListNameDialog(
      context,
      title: t.new_list,
      action: t.create,
    );
    if (name == null || !mounted) return;

    final list = await ref.read(myListsProvider.notifier).create(name);
    await ref
        .read(myListsFilterProvider.notifier)
        .select(list.id, selected: true);
    if (mounted) goToMyListPage(ref, list.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists;
    final lists = ref.watch(myListsProvider).lists;
    final selected = ref.watch(myListsFilterProvider).selected;
    final style = Theme.of(context).textTheme.bodySmall;

    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      floatingActionButton: FloatingActionButton.extended(
        // The theme's circle is too narrow for the text.
        shape: const StadiumBorder(),
        onPressed: () => unawaited(_create()),
        icon: const KurumiIcon(KurumiIcons.add),
        label: Text(t.new_list),
      ),
      body: ListView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 88,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(lists.isEmpty ? t.intro : t.button_note, style: style),
          ),
          for (final list in lists)
            ListTile(
              key: ValueKey(list.id),
              leading: Checkbox(
                value: selected.contains(list.id),
                onChanged: (value) => unawaited(
                  ref
                      .read(myListsFilterProvider.notifier)
                      .select(list.id, selected: value ?? false),
                ),
              ),
              title: Text(list.name),
              subtitle: Text(
                [
                  t.titles(n: list.titles.length),
                  if (list.missing > 0) t.need_tag(n: list.missing),
                ].join(' · '),
              ),
              trailing: const KurumiIcon(KurumiIcons.chevronRight),
              onTap: () => goToMyListPage(ref, list.id),
            ),
        ],
      ),
    );
  }
}
