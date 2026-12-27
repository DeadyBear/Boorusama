// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../settings/routes.dart';
import 'providers.dart';

/// Asks the user to back up, when nothing else does.
class SliverBackupReminder extends ConsumerWidget {
  const SliverBackupReminder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminder = ref.watch(backupReminderProvider);

    return SliverToBoxAdapter(
      child: reminder == null
          ? const SizedBox.shrink()
          : _Card(reminder: reminder),
    );
  }
}

class BackupReminderTile extends ConsumerWidget {
  const BackupReminderTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => KurumiSwitchListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    title: Text(context.t.backup_reminder.setting),
    value: ref.watch(backupReminderStateProvider.select((e) => e.enabled)),
    onChanged: (value) => unawaited(
      ref.read(backupReminderStateProvider.notifier).setEnabled(enabled: value),
    ),
  );
}

class _Card extends ConsumerWidget {
  const _Card({required this.reminder});

  final BackupReminder reminder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.backup_reminder;
    final theme = Theme.of(context);
    final notifier = ref.watch(backupReminderStateProvider.notifier);
    final (title, description, action) = switch (reminder) {
      BackupReminder.off => (t.off, t.off_description, t.set_up),
      BackupReminder.overdue => (
        t.overdue,
        t.overdue_description,
        t.open_settings,
      ),
    };

    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            Text(description),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: () => openBackupAndRestorePage(ref),
                  child: Text(action),
                ),
                TextButton(
                  onPressed: () => unawaited(notifier.snooze()),
                  child: Text(t.later),
                ),
                TextButton(
                  onPressed: () =>
                      unawaited(notifier.setEnabled(enabled: false)),
                  child: Text(t.never),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
