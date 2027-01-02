// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/url_launcher.dart';
import 'list_service.dart';
import 'my_lists.dart';
import 'title_matcher.dart';

const _kDefaultStatuses = {AnimeStatus.completed, AnimeStatus.watching};

/// Connects a new list to a site, or changes the [source] of [list]. Gives the ID of
/// the list, or null if it was cancelled.
Future<int?> showListSourceDialog(
  BuildContext context, {
  required ListService service,
  MyList? list,
  ListSource? source,
}) => showDialog<int>(
  context: context,
  builder: (_) =>
      ListSourceDialog(service: service, list: list, source: source),
);

String listProblemText(
  BuildContext context,
  ListProblem problem,
  ListService service,
) {
  final t = context.t.my_lists.sync.problems;

  return switch (problem) {
    ListProblem.userNotFound => t.user_not_found,
    ListProblem.private => t.private,
    ListProblem.badKey => t.bad_key,
    ListProblem.empty => t.empty,
    ListProblem.unavailable => t.unavailable(service: service.title),
  };
}

class ListSourceDialog extends ConsumerStatefulWidget {
  const ListSourceDialog({
    required this.service,
    this.list,
    this.source,
    super.key,
  });

  final ListService service;
  final MyList? list;
  final ListSource? source;

  @override
  ConsumerState<ListSourceDialog> createState() => _ListSourceDialogState();
}

class _ListSourceDialogState extends ConsumerState<ListSourceDialog> {
  late final _user = TextEditingController(text: widget.source?.user);
  late final _key = TextEditingController(text: ref.read(malClientIdProvider));
  late final _statuses = {
    ...widget.source?.statuses ?? _kDefaultStatuses,
  };
  var _running = false;
  ListProblem? _problem;

  @override
  void dispose() {
    _user.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final notifier = ref.read(myListsProvider.notifier);
    final old = widget.source;
    final oldKey = ref.read(malClientIdProvider);
    final user = _user.text.trim();
    final key = _key.text.trim();
    final source = ListSource(
      service: widget.service,
      user: user,
      statuses: _statuses,
      updatedAt: old?.updatedAt,
      version: old?.version ?? kListVersion,
    );

    List<ListedAnime>? anime;
    // Choosing other statuses works offline.
    if (old == null || old.user != user || (oldKey ?? '') != key) {
      setState(() {
        _running = true;
        _problem = null;
      });
      try {
        anime = await ref.read(listFetcherProvider)(
          widget.service,
          user,
          key: key.isEmpty ? null : key,
        );
      } on ListServiceException catch (e) {
        if (!mounted) return;
        setState(() {
          _running = false;
          _problem = e.problem;
        });
        return;
      }
      if (!mounted) return;
    }

    if (widget.service == ListService.mal) {
      await ref.read(malClientIdProvider.notifier).save(key);
    }
    var id = widget.list?.id;
    if (id == null) {
      id = (await notifier.create(widget.service.title, source: source)).id;
    } else if (old != null) {
      await notifier.setSource(id, old.key, source);
    }
    if (anime != null) await notifier.takeOver(id, source.key, anime);
    if (!mounted) return;

    unawaited(ref.read(titleMatcherProvider.notifier).start());
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.my_lists.sync;
    final needsKey = widget.service == ListService.mal;
    final isNew = widget.list == null;
    final problem = _problem;

    return AlertDialog(
      title: Text(
        isNew
            ? t.from(service: widget.service.title)
            : t.settings(service: widget.service.title),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            TextField(
              controller: _user,
              enabled: !_running,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: t.user,
                helperText: t.public_note,
              ),
            ),
            if (needsKey) ...[
              Text(t.client_id_note),
              TextField(
                controller: _key,
                enabled: !_running,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: t.client_id),
              ),
              TextButton(
                onPressed: () => unawaited(
                  launchExternalUrlString(
                    kMalApiUrl,
                    launcher: ref.read(externalUrlLauncherProvider),
                  ),
                ),
                child: Text(t.get_client_id),
              ),
            ],
            Text(t.count),
            Wrap(
              spacing: 8,
              children: [
                for (final status in AnimeStatus.values)
                  FilterChip(
                    label: Text(switch (status) {
                      AnimeStatus.completed => t.statuses.completed,
                      AnimeStatus.watching => t.statuses.watching,
                      AnimeStatus.paused => t.statuses.paused,
                      AnimeStatus.dropped => t.statuses.dropped,
                      AnimeStatus.planned => t.statuses.planned,
                    }),
                    selected: _statuses.contains(status),
                    onSelected: (value) => setState(() {
                      value ? _statuses.add(status) : _statuses.remove(status);
                    }),
                  ),
              ],
            ),
            if (problem != null)
              Text(
                listProblemText(context, problem, widget.service),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.generic.action.cancel),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_user, _key]),
          builder: (context, _) => FilledButton(
            onPressed:
                _running ||
                    _statuses.isEmpty ||
                    _user.text.trim().isEmpty ||
                    (needsKey && _key.text.trim().isEmpty)
                ? null
                : () => unawaited(_submit()),
            child: _running
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(isNew ? t.connect : context.t.generic.action.save),
          ),
        ),
      ],
    );
  }
}
