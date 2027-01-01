// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import 'package:boorusama/core/backups/auto/trigger.dart';
import 'package:boorusama/core/backups/auto/types.dart';
import 'package:boorusama/core/backups/reminder/providers.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/backups/zip/backup_notifier.dart';
import 'package:boorusama/core/backups/zip/providers.dart';
import 'package:boorusama/core/following/providers.dart';
import 'package:boorusama/core/my_lists/providers.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/platform.dart';

import '../../support/boorusama_test_runtime.dart';

void main() {
  final now = DateTime.now();
  const working = AutoBackupSettings(enabled: true, userSelectedPath: '/b');

  Future<ProviderContainer> app({
    AutoBackupSettings auto = AutoBackupSettings.disabled,
    bool launched = true,
    bool hasData = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
        appPlatformProvider.overrideWithValue(AppPlatform.android),
        settingsProvider.overrideWithValue(
          Settings.defaultSettings.copyWith(autoBackup: auto),
        ),
        bookmarkProvider.overrideWith(_NoBookmarks.new),
        backupTriggerProvider.overrideWith(() => _Trigger(launched)),
      ],
    );
    addTearDown(container.dispose);
    if (hasData) {
      await container.read(followedArtistsProvider.notifier).follow(['a']);
    }
    container.listen(backupReminderProvider, (_, _) {});
    return container;
  }

  test('reminds when nothing makes backups', () async {
    expect((await app()).read(backupReminderProvider), BackupReminder.off);
    // On, but without a folder.
    expect(
      (await app(
        auto: const AutoBackupSettings(enabled: true),
      )).read(backupReminderProvider),
      BackupReminder.off,
    );
    expect((await app(hasData: false)).read(backupReminderProvider), isNull);
    expect((await app(launched: false)).read(backupReminderProvider), isNull);
  });

  test('lists are worth a backup too', () async {
    final container = await app(hasData: false);
    await container.read(myListsProvider.notifier).create('Anime');
    expect(container.read(backupReminderProvider), BackupReminder.off);
  });

  test('backs up when coming back, but not all the time', () async {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(Settings.defaultSettings),
        loggerProvider.overrideWithValue(MultiChannelLogger(loggers: [])),
        backupProvider.overrideWith(_Backups.new),
      ],
    );
    addTearDown(container.dispose);
    final trigger = container.read(backupTriggerProvider.notifier);
    final backups = container.read(backupProvider.notifier) as _Backups;

    // The app isn't ready yet.
    await trigger.triggerOnResume();
    expect(backups.checks, 0);
    await trigger.triggerOnAppLaunch();
    await trigger.triggerOnResume();
    expect(backups.checks, 1);

    trigger.state = trigger.state.copyWith(
      lastTriggerTime: () => now.subtract(const Duration(hours: 2)),
    );
    await trigger.triggerOnResume();
    await trigger.triggerOnResume();
    expect(backups.checks, 2);
  });

  test('reminds when automatic backups stopped working', () async {
    Future<BackupReminder?> after(int days) async => (await app(
      auto: working.copyWith(
        lastBackupTime: () => now.subtract(Duration(days: days)),
      ),
    )).read(backupReminderProvider);

    expect(await after(8), isNull);
    expect(await after(15), BackupReminder.overdue);
    expect(
      (await app(auto: working)).read(backupReminderProvider),
      BackupReminder.overdue,
    );
  });

  test('goes away when asked, or after a backup', () async {
    for (final action in <Future<void> Function(BackupReminderNotifier)>[
      (e) => e.snooze(),
      (e) => e.setEnabled(enabled: false),
      (e) => e.markBackedUp(),
    ]) {
      final container = await app();
      await action(container.read(backupReminderStateProvider.notifier));
      expect(container.read(backupReminderProvider), isNull);

      // And stays away.
      container.invalidate(backupReminderStateProvider);
      expect(container.read(backupReminderProvider), isNull);
    }
  });
}

class _Backups extends BackupNotifier {
  var checks = 0;

  @override
  Future<void> performAutoBackupIfNeeded(AutoBackupSettings settings) async {
    checks++;
  }
}

class _NoBookmarks extends BookmarkNotifier {
  @override
  Future<BookmarkState> build() async =>
      const BookmarkState(bookmarks: ISet.empty());
}

class _Trigger extends BackupTriggerNotifier {
  _Trigger(this.launched);

  final bool launched;

  @override
  BackupTriggerState build() =>
      BackupTriggerState(lastTriggerTime: null, hasTriggeredOnce: launched);
}
