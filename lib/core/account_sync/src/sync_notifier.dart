// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../foundation/loggers.dart';
import '../../boorus/engine/providers.dart';
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import 'booru_sync_site.dart';
import 'sync_job.dart';
import 'sync_runner.dart';
import 'sync_store.dart';

final syncStoreProvider = Provider<SyncStore>(
  (ref) => SyncStore(ref.watch(miscDataStoreProvider)),
);

/// The last sync, or null if there never was one. Runs while the app is open.
final syncProvider = NotifierProvider<SyncNotifier, SyncJob?>(SyncNotifier.new);

/// Waits between requests. Replaced in tests.
final syncDelayProvider = Provider<Future<void> Function(Duration)>(
  (ref) => Future.delayed,
);

final syncCanLikeProvider = FutureProvider.autoDispose
    .family<bool, BooruConfigAuth>(
      (ref, auth) async =>
          await ref
              .watch(booruEngineRegistryProvider)
              .getRepository(auth.booruType)
              ?.canAddToFavorites(ref, auth) ??
          false,
    );

class SyncNotifier extends Notifier<SyncJob?> {
  SyncRunner? _runner;

  @override
  SyncJob? build() {
    ref.onDispose(() => _runner?.stop());

    return switch (ref.watch(syncStoreProvider).loadJob()) {
      // The app was closed while it ran.
      final job? when job.isActive => job.copyWith(
        status: SyncStatus.paused,
        pause: () => SyncPause.interrupted,
      ),
      final job => job,
    };
  }

  void start({
    required BooruConfig from,
    required BooruConfig to,
    required bool bothWays,
    required bool likes,
    required bool bookmarks,
  }) {
    if (_runner != null || from.id == to.id) return;

    _run(
      SyncJob(
        from: from.id,
        to: to.id,
        bothWays: bothWays,
        likes: likes,
        bookmarks: bookmarks,
      ),
    );
  }

  void resume() {
    final job = state;
    if (_runner != null || job == null || job.status != SyncStatus.paused) {
      return;
    }
    final mustWait = job.waitUntil?.isAfter(DateTime.now()) ?? false;

    _run(
      job.copyWith(
        status: mustWait ? SyncStatus.waiting : SyncStatus.running,
        pause: () => null,
      ),
    );
  }

  void pause() => _runner?.stop();

  /// The saved profiles of the job, if both still exist.
  (BooruConfig, BooruConfig)? sitesOf(SyncJob job) {
    final configs = ref.read(booruConfigProvider);
    final from = configs.firstWhereOrNull((e) => e.id == job.from);
    final to = configs.firstWhereOrNull((e) => e.id == job.to);

    return from != null && to != null ? (from, to) : null;
  }

  void _run(SyncJob job) {
    final sites = sitesOf(job);
    if (sites == null) return;

    final (from, to) = sites;
    final runner = _runner = SyncRunner(
      job: job,
      sites: {
        from.id: ref.read(syncSiteProvider(from)),
        to.id: ref.read(syncSiteProvider(to)),
      },
      store: ref.read(syncStoreProvider),
      delay: ref.read(syncDelayProvider),
      onChanged: (job) => state = job,
    );
    state = job;
    final logger = ref.read(loggerProvider);

    unawaited(
      runner
          .run()
          .catchError((Object e) {
            logger.error('Sync', 'Stopped: ${e.runtimeType}');
            state = state?.copyWith(
              status: SyncStatus.paused,
              pause: () => SyncPause.interrupted,
            );
          })
          .whenComplete(() => _runner = null),
    );
  }
}
