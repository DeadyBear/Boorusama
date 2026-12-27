// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

// Project imports:
import '../../config_widgets/website_logo.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../save_everywhere/widgets.dart';
import '../../settings/widgets.dart';
import '../../posts/favorites/src/widgets/remembered_likes_card.dart';
import 'sync_job.dart';
import 'sync_notifier.dart';

class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key});

  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  int? _from;
  int? _to;
  var _likes = true;
  var _bookmarks = true;
  var _bothWays = false;

  @override
  void initState() {
    super.initState();
    final job = ref.read(syncProvider);
    if (job != null) {
      _from = job.from;
      _to = job.to;
      _likes = job.likes;
      _bookmarks = job.bookmarks;
      _bothWays = job.bothWays;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.account_sync;
    final job = ref.watch(syncProvider);
    final configs = ref.watch(booruConfigProvider);
    final from = configs.firstWhereOrNull((e) => e.id == _from);
    final to = configs.firstWhereOrNull((e) => e.id == _to);
    final active = job?.isActive ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                ListTile(
                  leading: const KurumiIcon(KurumiIcons.saveEverywhereLegacy),
                  title: Text(context.t.save_everywhere.title),
                  subtitle: Text(context.t.save_everywhere.entry),
                  onTap: () => unawaited(showSaveEverywhereSheet(context)),
                ),
                const FavoriteOnBookmarkTile(),
              ],
            ),
          ),
          const RememberedLikesCard(),
          if (job != null) ...[
            _ProgressCard(job: job),
            const SizedBox(height: 16),
          ],
          if (!active) ...[
            _SitePicker(
              label: t.from,
              value: from,
              configs: configs,
              onChanged: (site) => setState(() => _from = site.id),
            ),
            Center(
              child: IconButton(
                tooltip: t.swap,
                onPressed: () => setState(() {
                  final from = _from;
                  _from = _to;
                  _to = from;
                }),
                icon: const KurumiIcon(KurumiIcons.swap),
              ),
            ),
            _SitePicker(
              label: t.to,
              value: to,
              configs: configs,
              onChanged: (site) => setState(() => _to = site.id),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.likes),
              value: _likes,
              onChanged: (value) => setState(() => _likes = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.bookmarks),
              value: _bookmarks,
              onChanged: (value) => setState(() => _bookmarks = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.both_ways),
              subtitle: Text(t.both_ways_description),
              value: _bothWays,
              onChanged: (value) => setState(() => _bothWays = value),
            ),
            if (_likes)
              for (final site in [from, to].nonNulls.toSet())
                _LikeProblem(site: site),
            const SizedBox(height: 8),
            FilledButton(
              onPressed:
                  from != null &&
                      to != null &&
                      from.id != to.id &&
                      (_likes || _bookmarks)
                  ? () => ref
                        .read(syncProvider.notifier)
                        .start(
                          from: from,
                          to: to,
                          bothWays: _bothWays,
                          likes: _likes,
                          bookmarks: _bookmarks,
                        )
                  : null,
              child: Text(
                job?.status == SyncStatus.paused ? t.start_over : t.start,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            t.explanation,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SitePicker extends StatelessWidget {
  const _SitePicker({
    required this.label,
    required this.value,
    required this.configs,
    required this.onChanged,
  });

  final String label;
  final BooruConfig? value;
  final Iterable<BooruConfig> configs;
  final ValueChanged<BooruConfig> onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    isEmpty: value == null,
    child: DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        isDense: true,
        isExpanded: true,
        value: value?.id,
        onChanged: (id) {
          final site = configs.firstWhereOrNull((e) => e.id == id);
          if (site != null) onChanged(site);
        },
        items: [
          for (final site in configs)
            DropdownMenuItem(
              value: site.id,
              child: Row(
                spacing: 12,
                children: [
                  ConfigAwareWebsiteLogo.fromConfig(
                    site.auth,
                    width: 20,
                    height: 20,
                  ),
                  Expanded(
                    child: Text(site.name, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class _LikeProblem extends ConsumerWidget {
  const _LikeProblem({required this.site});

  final BooruConfig site;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(syncCanLikeProvider(site.auth))) {
        AsyncData(value: false) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.t.account_sync.cannot_like(site: site.name),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        _ => const SizedBox.shrink(),
      };
}

class _ProgressCard extends ConsumerStatefulWidget {
  const _ProgressCard({required this.job});

  final SyncJob job;

  @override
  ConsumerState<_ProgressCard> createState() => _ProgressCardState();
}

class _ProgressCardState extends ConsumerState<_ProgressCard> {
  /// Counts down while waiting.
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_ProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.job.status != widget.job.status) _update();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    if (widget.job.isActive) _keepAwake(false);
    super.dispose();
  }

  void _update() {
    // The system stops the sync when the screen turns off.
    _keepAwake(widget.job.isActive);

    _ticker?.cancel();
    _ticker = widget.job.status == SyncStatus.waiting
        ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}))
        : null;
  }

  void _keepAwake(bool enable) => unawaited(
    WakelockPlus.toggle(enable: enable).catchError((Object _) {}),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.t.account_sync;
    final job = widget.job;
    final notifier = ref.watch(syncProvider.notifier);
    final sites = {
      for (final site in ref.watch(booruConfigProvider)) site.id: site.name,
    };
    String nameOf(int? id) => sites[id] ?? '?';

    final step = job.currentStep;
    final counts = job.counts;
    final sitesExist = notifier.sitesOf(job) != null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              '${nameOf(job.from)} ${job.bothWays ? '⇄' : '→'} '
              '${nameOf(job.to)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_statusOf(context, job, nameOf) case final status?)
              Text(status),
            if (step != null) ...[
              Text(
                switch (step.kind) {
                  SyncStepKind.listLikes => t.listing(
                    site: nameOf(step.from),
                    page: job.position,
                  ),
                  SyncStepKind.copy => t.copying(
                    from: nameOf(step.from),
                    to: nameOf(step.to),
                    done: job.position,
                    total: job.total ?? '…',
                  ),
                },
              ),
              LinearProgressIndicator(
                value: switch (job.total) {
                  final total? when total > 0 => job.position / total,
                  _ => job.isActive ? null : 0,
                },
              ),
            ],
            Text(
              [
                t.liked(n: counts.liked),
                t.bookmarked(n: counts.bookmarked),
                t.already_there(n: counts.alreadyThere),
                t.missing(n: counts.missing),
                if (counts.withoutMd5 > 0) t.without_md5(n: counts.withoutMd5),
                if (counts.failed > 0) t.failed(n: counts.failed),
              ].join('\n'),
            ),
            if (job.isActive)
              OutlinedButton(
                onPressed: notifier.pause,
                child: Text(t.pause),
              )
            else if (job.status == SyncStatus.paused)
              FilledButton(
                onPressed: sitesExist ? notifier.resume : null,
                child: Text(t.resume),
              ),
          ],
        ),
      ),
    );
  }

  String? _statusOf(
    BuildContext context,
    SyncJob job,
    String Function(int? id) nameOf,
  ) {
    final t = context.t.account_sync;
    final site = nameOf(job.troubleSite);

    return switch (job.status) {
      SyncStatus.running => null,
      SyncStatus.finished => t.finished,
      SyncStatus.waiting => t.waiting(
        site: site,
        time: _format(job.waitUntil?.difference(DateTime.now())),
      ),
      SyncStatus.paused => switch (job.pause) {
        SyncPause.unauthorized => t.unauthorized(site: site),
        SyncPause.siteTrouble => t.site_trouble(site: site),
        SyncPause.likesRefused => t.likes_refused(site: site),
        SyncPause.user || SyncPause.interrupted || null => t.paused,
      },
    };
  }

  String _format(Duration? left) {
    final seconds = left == null || left.isNegative ? 0 : left.inSeconds;

    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
