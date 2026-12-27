// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/url_launcher.dart';
import 'upstream_commit.dart';
import 'upstream_updates_notifier.dart';

/// What was added to the original project since this app was built.
class UpstreamUpdatesPage extends ConsumerStatefulWidget {
  const UpstreamUpdatesPage({super.key});

  @override
  ConsumerState<UpstreamUpdatesPage> createState() =>
      _UpstreamUpdatesPageState();
}

class _UpstreamUpdatesPageState extends ConsumerState<UpstreamUpdatesPage> {
  @override
  void initState() {
    super.initState();
    // Providers can't change while the page is being built.
    unawaited(Future.microtask(_check));
  }

  Future<void> _check() async {
    if (!mounted) return;
    final notifier = ref.read(upstreamUpdatesProvider.notifier);
    await notifier.check();
    if (mounted) await notifier.markSeen();
  }

  void _open(String url) => unawaited(
    launchExternalUrlString(
      url,
      launcher: ref.read(externalUrlLauncherProvider),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.t.upstream_updates;
    final base = ref.watch(upstreamCommitProvider);
    final updates = ref.watch(upstreamUpdatesProvider);
    final commits = updates.commits;

    return Scaffold(
      appBar: AppBar(
        title: Text(t.title),
        actions: [
          if (base != null)
            IconButton(
              tooltip: t.open_github,
              onPressed: () => _open(upstreamCompareUrl(base)),
              icon: const KurumiIcon(KurumiIcons.openExternalArrow),
            ),
        ],
      ),
      body: base == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(t.unknown_base, textAlign: TextAlign.center),
              ),
            )
          : ListView.builder(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 16,
              ),
              itemCount: commits.length + 1,
              itemBuilder: (context, index) => index == 0
                  ? _Status(updates: updates, onCheck: _check)
                  : _CommitTile(
                      commit: commits[index - 1],
                      onTap: () => _open(upstreamCommitUrl(commits[index - 1])),
                    ),
            ),
    );
  }
}

class _Status extends ConsumerWidget {
  const _Status({required this.updates, required this.onCheck});

  final UpstreamUpdates updates;
  final Future<void> Function() onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.upstream_updates;
    final theme = Theme.of(context);
    final count = updates.commits.length;
    final checkedAt = updates.checkedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              if (checkedAt != null)
                Text(
                  switch (updates) {
                    UpstreamUpdates(hasMore: true) => t.many(n: count),
                    _ when count > 0 => t.count(n: count),
                    _ => t.none,
                  },
                  style: theme.textTheme.titleLarge,
                ),
              if (count > 0) Text(t.description),
              if (updates.failed)
                Text(
                  t.failed,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              if (checkedAt != null)
                Text(
                  t.last_checked(
                    time: checkedAt.fuzzify(
                      locale: Localizations.localeOf(context),
                    ),
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              FilledButton(
                onPressed: updates.checking ? null : () => unawaited(onCheck()),
                child: Text(updates.checking ? t.checking : t.check),
              ),
            ],
          ),
        ),
        SwitchListTile(
          title: Text(t.automatic),
          subtitle: Text(t.automatic_description),
          value: updates.automatic,
          onChanged: (value) => unawaited(
            ref.read(upstreamUpdatesProvider.notifier).setAutomatic(value),
          ),
        ),
        const Divider(),
      ],
    );
  }
}

class _CommitTile extends StatelessWidget {
  const _CommitTile({required this.commit, required this.onTap});

  final UpstreamCommit commit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(commit.title),
    subtitle: Text(
      [
        if (commit.date case final date?)
          date.fuzzify(locale: Localizations.localeOf(context)),
        commit.shortSha,
      ].join(' · '),
    ),
    onTap: onTap,
  );
}
