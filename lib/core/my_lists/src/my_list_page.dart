// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import 'add_titles_sheet.dart';
import 'list_source_dialog.dart';
import 'list_updater.dart';
import 'my_lists.dart';
import 'name_dialog.dart';
import 'title_matcher.dart';
import 'title_names.dart';
import 'title_sheet.dart';

enum _MenuAction { source, retry, rename, delete }

/// The titles of a list and the tags they were matched with.
class MyListPage extends ConsumerStatefulWidget {
  const MyListPage({required this.id, super.key});

  final int id;

  @override
  ConsumerState<MyListPage> createState() => _MyListPageState();
}

class _MyListPageState extends ConsumerState<MyListPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final names = await showAddTitlesSheet(context);
    if (names == null || !mounted) return;

    final added = await ref
        .read(myListsProvider.notifier)
        .addTitles(widget.id, names);
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.t.my_lists.added(n: added))));
    unawaited(ref.read(titleMatcherProvider.notifier).start());
  }

  Future<void> _onMenu(_MenuAction action, MyList list) async {
    final t = context.t.my_lists;
    final notifier = ref.read(myListsProvider.notifier);

    switch (action) {
      case _MenuAction.source:
        await showListSourceDialog(
          context,
          service: list.source!.service,
          list: list,
        );
      case _MenuAction.retry:
        await notifier.retryMissing(list.id);
        if (mounted) unawaited(ref.read(titleMatcherProvider.notifier).start());
      case _MenuAction.rename:
        final name = await showListNameDialog(
          context,
          title: t.rename,
          action: context.t.generic.action.save,
          initialName: list.name,
        );
        if (name != null) await notifier.rename(list.id, name);
      case _MenuAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(t.delete),
            content: Text(t.delete_confirm(name: list.name)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t.generic.action.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(context.t.generic.action.delete),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;

        Navigator.of(context).pop();
        await ref
            .read(myListsFilterProvider.notifier)
            .select(list.id, selected: false);
        await notifier.delete(list.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists;
    final list = ref.watch(myListsProvider).byId(widget.id);
    // It was just deleted.
    if (list == null) return Scaffold(appBar: AppBar());

    return Scaffold(
      appBar: AppBar(
        title: Text(list.name),
        actions: [
          PopupMenuButton<_MenuAction>(
            onSelected: (action) => unawaited(_onMenu(action, list)),
            itemBuilder: (_) => [
              if (list.source case final source?)
                PopupMenuItem(
                  value: _MenuAction.source,
                  child: Text(t.sync.settings(service: source.service.title)),
                ),
              if (list.missing > 0)
                PopupMenuItem(
                  value: _MenuAction.retry,
                  child: Text(t.retry_missing),
                ),
              PopupMenuItem(value: _MenuAction.rename, child: Text(t.rename)),
              PopupMenuItem(value: _MenuAction.delete, child: Text(t.delete)),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        // The theme's circle is too narrow for the text.
        shape: const StadiumBorder(),
        onPressed: () => unawaited(_add()),
        icon: const KurumiIcon(KurumiIcons.add),
        label: Text(t.add),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.source case final source?)
            _SourceBar(list: list, source: source),
          const _MatchStatus(),
          if (list.counted.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    list.source == null ? t.empty : t.sync.none_counted,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else ...[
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
                    _Titles(list: list, query: value.text),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Titles extends ConsumerWidget {
  const _Titles({required this.list, required this.query});

  final MyList list;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;
    final colors = Theme.of(context).colorScheme;
    final key = query.trim().isEmpty ? '' : titleKey(query);
    final found = list.counted.where(
      (e) =>
          e.key.contains(key) ||
          e.otherNames.any((e) => titleKey(e).contains(key)) ||
          (e.tags ?? []).any((e) => e.contains(key)),
    );
    // Those that need the user come first.
    final titles = [
      ...found.where((e) => e.needsTag),
      ...found.where((e) => !e.needsTag),
    ];

    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 88,
      ),
      itemCount: titles.length,
      itemBuilder: (context, index) {
        final title = titles[index];

        return ListTile(
          key: ValueKey(title.key),
          title: Text(title.name),
          subtitle: title.needsTag
              ? Text(t.missing, style: TextStyle(color: colors.error))
              : Text(
                  title.tags?.join(', ').replaceAll('_', ' ') ?? t.pending,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: title.needsTag
              ? null
              : Switch(
                  value: title.enabled,
                  onChanged: (value) => unawaited(
                    ref
                        .read(myListsProvider.notifier)
                        .setEnabled(list.id, title.key, enabled: value),
                  ),
                ),
          onTap: () => unawaited(
            showTitleSheet(context, listId: list.id, titleKey: title.key),
          ),
        );
      },
    );
  }
}

/// Where the list comes from, and how old it is.
class _SourceBar extends ConsumerWidget {
  const _SourceBar({required this.list, required this.source});

  final MyList list;
  final ListSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists.sync;
    final updates = ref.watch(listUpdaterProvider);
    final running = updates.running.contains(list.id);
    final problem = updates.problems[list.id];

    return ListTile(
      title: Text('${source.service.title} · ${source.user}'),
      subtitle: problem != null
          ? Text(
              t.failed(
                reason: listProblemText(context, problem, source.service),
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          : Text(
              running
                  ? t.updating
                  : t.updated(time: _timeSince(context, source.updatedAt)),
            ),
      trailing: running
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: t.refresh,
              onPressed: () => unawaited(
                ref.read(listUpdaterProvider.notifier).update(list.id),
              ),
              icon: const KurumiIcon(KurumiIcons.refresh),
            ),
    );
  }
}

String _timeSince(BuildContext context, DateTime? date) {
  final t = context.t.my_lists.sync;
  final hours = date == null ? null : DateTime.now().difference(date).inHours;

  return switch (hours) {
    null => t.never,
    < 1 => t.just_now,
    < 48 => t.hours_ago(n: hours),
    _ => t.days_ago(n: hours ~/ 24),
  };
}

class _MatchStatus extends ConsumerWidget {
  const _MatchStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;
    final (:status, :done, :total) = ref.watch(titleMatcherProvider);

    return switch (status) {
      TitleMatchStatus.idle => const SizedBox.shrink(),
      TitleMatchStatus.running => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(value: total == 0 ? null : done / total),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              t.looking(done: done, total: total),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      TitleMatchStatus.noSite => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(t.no_site),
      ),
      TitleMatchStatus.failed => ListTile(
        leading: const KurumiIcon(KurumiIcons.warning),
        title: Text(t.lookup_failed),
        trailing: TextButton(
          onPressed: () =>
              unawaited(ref.read(titleMatcherProvider.notifier).start()),
          child: Text(context.t.generic.action.retry),
        ),
      ),
    };
  }
}
