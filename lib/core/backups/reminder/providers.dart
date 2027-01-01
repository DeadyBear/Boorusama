// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/platform.dart';
import '../../bookmarks/providers.dart';
import '../../cache/providers.dart';
import '../../following/providers.dart';
import '../../my_lists/providers.dart';
import '../../posts/hidden/providers.dart';
import '../../settings/providers.dart';
import '../auto/trigger.dart';
import '../zip/providers.dart';

const _kStoreKey = 'backup_reminder';
const _kSnooze = Duration(days: 14);

/// How long a backup made by hand is good for.
const _kManualBackupAge = Duration(days: 14);

enum BackupReminder {
  /// Nothing makes backups.
  off,

  /// Automatic backups are on but none was made for a while.
  overdue,
}

class BackupReminderState extends Equatable {
  const BackupReminderState({
    this.enabled = true,
    this.snoozedUntil,
    this.lastManualBackup,
  });

  final bool enabled;
  final DateTime? snoozedUntil;
  final DateTime? lastManualBackup;

  @override
  List<Object?> get props => [enabled, snoozedUntil, lastManualBackup];
}

final backupReminderStateProvider =
    NotifierProvider<BackupReminderNotifier, BackupReminderState>(
      BackupReminderNotifier.new,
    );

class BackupReminderNotifier extends Notifier<BackupReminderState> {
  @override
  BackupReminderState build() =>
      _decode(ref.watch(miscDataStoreProvider).get(_kStoreKey));

  Future<void> snooze() => _save(
    BackupReminderState(
      enabled: state.enabled,
      snoozedUntil: DateTime.now().add(_kSnooze),
      lastManualBackup: state.lastManualBackup,
    ),
  );

  Future<void> setEnabled({required bool enabled}) => _save(
    BackupReminderState(
      enabled: enabled,
      lastManualBackup: state.lastManualBackup,
    ),
  );

  Future<void> markBackedUp() => _save(
    BackupReminderState(
      enabled: state.enabled,
      snoozedUntil: state.snoozedUntil,
      lastManualBackup: DateTime.now(),
    ),
  );

  Future<void> _save(BackupReminderState value) {
    state = value;
    return ref
        .read(miscDataStoreProvider)
        .put(
          _kStoreKey,
          jsonEncode({
            'enabled': value.enabled,
            'snoozedUntil': value.snoozedUntil?.toIso8601String(),
            'lastManualBackup': value.lastManualBackup?.toIso8601String(),
          }),
        );
  }

  BackupReminderState _decode(String? value) {
    if (value == null) return const BackupReminderState();

    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    try {
      return switch (jsonDecode(value)) {
        final Map<String, dynamic> json => BackupReminderState(
          enabled: json['enabled'] != false,
          snoozedUntil: date(json['snoozedUntil']),
          lastManualBackup: date(json['lastManualBackup']),
        ),
        _ => const BackupReminderState(),
      };
    } on FormatException {
      return const BackupReminderState();
    }
  }
}

/// Whether there is something the user made in the app and could lose.
final _hasDataToLoseProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(followedArtistsProvider).isNotEmpty ||
      ref.watch(hiddenArtistNamesProvider).isNotEmpty ||
      ref.watch(myListsProvider.select((e) => e.lists.isNotEmpty)) ||
      (ref.watch(bookmarkProvider).valueOrNull?.bookmarks.isNotEmpty ?? false),
);

/// What to remind the user of, if anything.
final backupReminderProvider = Provider.autoDispose<BackupReminder?>((ref) {
  final reminder = ref.watch(backupReminderStateProvider);
  final now = DateTime.now();
  if (!reminder.enabled || (reminder.snoozedUntil?.isAfter(now) ?? false)) {
    return null;
  }
  // The backup for this launch may still be on its way.
  if (!ref.watch(backupTriggerProvider).hasTriggeredOnce ||
      ref.watch(backupProvider.select((e) => e.isActive))) {
    return null;
  }

  final auto = ref.watch(settingsProvider.select((e) => e.autoBackup));
  final running =
      auto.enabled &&
      (!ref.watch(appPlatformProvider).isAndroid ||
          (auto.userSelectedPath?.isNotEmpty ?? false));

  bool isRecent(DateTime? last, Duration age) =>
      last != null && now.difference(last) < age;

  if (isRecent(reminder.lastManualBackup, _kManualBackupAge) ||
      isRecent(
        auto.lastBackupTime,
        running ? auto.frequency.duration * 2 : _kManualBackupAge,
      ) ||
      !ref.watch(_hasDataToLoseProvider)) {
    return null;
  }

  return running ? BackupReminder.overdue : BackupReminder.off;
});
