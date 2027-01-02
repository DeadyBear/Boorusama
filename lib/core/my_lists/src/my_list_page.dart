// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/picker.dart';
import 'add_titles_sheet.dart';
import 'backloggd_page.dart';
import 'list_exporter.dart';
import 'list_importer.dart';
import 'list_source_dialog.dart';
import 'list_updater.dart';
import 'my_lists.dart';
import 'name_dialog.dart';
import 'routes.dart';
import 'tag_picture.dart';
import 'title_matcher.dart';
import 'title_names.dart';
import 'title_sheet.dart';

enum _MenuAction { compact, backloggd, merge, retry, rename, delete }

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

  Future<void> _merge(MyList list) async {
    final t = context.t.my_lists;
    final other = await showDialog<MyList>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(t.merge_with),
        children: [
          for (final other in ref.read(myListsProvider).lists)
            if (other.id != list.id)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(other),
                child: Text('${other.name} · ${t.titles(n: other.length)}'),
              ),
        ],
      ),
    );
    if (other == null || !mounted) return;

    final name = await showListNameDialog(
      context,
      title: t.merge_title(first: list.name, second: other.name),
      description: t.merge_description(name: other.name),
      action: t.merge,
      initialName: list.name,
    );
    if (name == null || !mounted) return;

    final filter = ref.read(myListsFilterProvider.notifier);
    final wasSelected = ref
        .read(myListsFilterProvider)
        .selected
        .contains(other.id);
    await ref
        .read(myListsProvider.notifier)
        .merge(list.id, other.id, name: name);
    if (!wasSelected) return;

    await filter.select(other.id, selected: false);
    await filter.select(list.id, selected: true);
  }

  Future<void> _import(MyList list) async {
    final file = await pickTagList(context, ref);
    if (file == null || !mounted) return;

    final added = await ref
        .read(myListsProvider.notifier)
        .importTags(list.id, file.tags);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.t.my_lists.imported(n: added))),
    );
  }

  Future<void> _export(MyList list) => pickDirectoryPathToastOnError(
    context: context,
    picker: ref.read(appFilePickerProvider),
    onPick: (path) => unawaited(_exportTo(list, path)),
  );

  Future<void> _exportTo(MyList list, String path) async {
    final t = context.t.my_lists;
    String message;
    try {
      final file = await ref.read(listExporterProvider).export(list, path);
      message = t.exported(file: file);
    } catch (_) {
      message = t.export_failed;
    }
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onMenu(_MenuAction action, MyList list) async {
    final t = context.t.my_lists;
    final notifier = ref.read(myListsProvider.notifier);

    switch (action) {
      case _MenuAction.compact:
        await notifier.setCompact(list.id, compact: !list.compact);
      case _MenuAction.backloggd:
        final user = await askBackloggdUser(context, ref);
        if (user != null && mounted) {
          goToBackloggdPage(ref, list.id, user: user);
        }
      case _MenuAction.merge:
        await _merge(list);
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
          IconButton(
            tooltip: t.import_tags,
            onPressed: () => unawaited(_import(list)),
            icon: const KurumiIcon(KurumiIcons.folder),
          ),
          IconButton(
            tooltip: t.export_tags,
            onPressed: excludedTagsOf(list).isEmpty
                ? null
                : () => unawaited(_export(list)),
            icon: const KurumiIcon(KurumiIcons.save),
          ),
          PopupMenuButton<_MenuAction>(
            onSelected: (action) => unawaited(_onMenu(action, list)),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: _MenuAction.compact,
                checked: list.compact,
                child: Text(t.compact),
              ),
              PopupMenuItem(
                value: _MenuAction.backloggd,
                child: Text(t.backloggd.add_from),
              ),
              if (ref.read(myListsProvider).lists.length > 1)
                PopupMenuItem(
                  value: _MenuAction.merge,
                  child: Text(t.merge_with),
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
          for (final source in list.sources)
            _SourceBar(list: list, source: source),
          const _MatchStatus(),
          if (list.counted.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    list.sources.isEmpty ? t.empty : t.sync.none_counted,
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

class _Titles extends ConsumerStatefulWidget {
  const _Titles({required this.list, required this.query});

  final MyList list;
  final String query;

  @override
  ConsumerState<_Titles> createState() => _TitlesState();
}

class _TitlesState extends ConsumerState<_Titles> {
  /// Main tags of the series whose titles are shown.
  final _expanded = <String>{};

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final query = widget.query;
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
    final rows = <Widget>[
      if (!list.compact)
        for (final title in titles) _TitleTile(list: list, title: title)
      else
        for (final group in groupTitles(titles))
          if (group.length == 1)
            _TitleTile(list: list, title: group.single)
          else ...[
            _SeriesTile(
              list: list,
              titles: group,
              expanded: _expanded.contains(group.first.tags!.first),
              onTap: () => setState(() {
                final tag = group.first.tags!.first;
                if (!_expanded.remove(tag)) _expanded.add(tag);
              }),
            ),
            if (_expanded.contains(group.first.tags!.first))
              for (final title in group)
                _TitleTile(list: list, title: title, indented: true),
          ],
    ];

    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 88,
      ),
      itemCount: rows.length,
      itemBuilder: (_, index) => rows[index],
    );
  }
}

class _TitleTile extends ConsumerWidget {
  const _TitleTile({
    required this.list,
    required this.title,
    this.indented = false,
  });

  final MyList list;
  final ListTitle title;
  final bool indented;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.my_lists;

    return ListTile(
      leading: TagPicture.title(
        key: ValueKey(title.key),
        tag: title.tags?.firstOrNull,
        cover: title.cover,
        size: 48,
      ),
      contentPadding: indented
          ? const EdgeInsets.only(left: 40, right: 24)
          : null,
      title: Text(title.name),
      subtitle: title.needsTag
          ? Text(
              t.missing,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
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
                ref.read(myListsProvider.notifier).setEnabled(list.id, {
                  title.key,
                }, enabled: value),
              ),
            ),
      onTap: () => unawaited(
        showTitleSheet(context, listId: list.id, titleKey: title.key),
      ),
    );
  }
}

/// Titles with the same tag, as one. Its switch is for all of them, since the
/// images of one are the images of the others.
class _SeriesTile extends ConsumerWidget {
  const _SeriesTile({
    required this.list,
    required this.titles,
    required this.expanded,
    required this.onTap,
  });

  final MyList list;
  final List<ListTitle> titles;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The name without a season or subtitle is the shortest one.
    final name = titles
        .map((e) => e.name)
        .reduce((a, b) => b.length < a.length ? b : a);
    final tag = titles.first.tags!.first.replaceAll('_', ' ');

    return ListTile(
      leading: TagPicture.title(
        key: ValueKey(titles.first.key),
        tag: titles.first.tags!.first,
        cover: titles.map((e) => e.cover).nonNulls.firstOrNull,
        size: 48,
      ),
      title: Text(name),
      subtitle: Text(
        '${context.t.my_lists.titles(n: titles.length)} · $tag',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KurumiIcon(
            expanded ? KurumiIcons.chevronUp : KurumiIcons.chevronDown,
          ),
          const SizedBox(width: 8),
          Switch(
            value: titles.any((e) => e.enabled),
            onChanged: (value) => unawaited(
              ref.read(myListsProvider.notifier).setEnabled(
                list.id,
                {for (final title in titles) title.key},
                enabled: value,
              ),
            ),
          ),
        ],
      ),
      onTap: onTap,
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
    final id = (list.id, source.key);
    final updates = ref.watch(listUpdaterProvider);
    final running = updates.running.contains(id);
    final problem = updates.problems[id];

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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (running)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: t.refresh,
              onPressed: () => unawaited(
                ref.read(listUpdaterProvider.notifier).update(id),
              ),
              icon: const KurumiIcon(KurumiIcons.refresh),
            ),
          IconButton(
            tooltip: t.settings(service: source.service.title),
            onPressed: () => unawaited(
              showListSourceDialog(
                context,
                service: source.service,
                list: list,
                source: source,
              ),
            ),
            icon: const KurumiIcon(KurumiIcons.settings),
          ),
        ],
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
