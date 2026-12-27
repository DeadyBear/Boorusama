// Dart imports:
import 'dart:async';

// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../foundation/loggers.dart';
import '../../../../account_sync/providers.dart';
import '../../../../account_sync/types.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import 'favorites_notifier.dart';
import 'liked_posts.dart';

const _kMaxTries = 4;
const _kRateLimitDelay = Duration(seconds: 30);
const _kRetryDelay = Duration(seconds: 5);

/// Looking for new likes never goes further than this.
const _kMaxNewPages = 10;
const _kCheckInterval = Duration(hours: 12);

typedef LikesImport = ({
  bool running,

  /// How many likes were read so far.
  int read,
  bool failed,
});

/// Reads the likes of a profile from its site, by profile ID.
final likesImportProvider =
    NotifierProvider.family<LikesImportNotifier, LikesImport, int>(
      LikesImportNotifier.new,
    );

class LikesImportNotifier extends FamilyNotifier<LikesImport, int> {
  var _stopped = false;
  var _disposed = false;

  @override
  LikesImport build(int arg) {
    ref.onDispose(() => _stopped = _disposed = true);
    return (running: false, read: 0, failed: false);
  }

  /// Reads all likes.
  Future<void> start() => _run(all: true);

  /// Reads the likes since the last time, if that was a while ago.
  Future<void> catchUp() async {
    final account = _account;
    if (account == null) return;

    final liked = ref.read(likedPostsProvider(account));
    if (!liked.complete) return;
    final age = switch (liked.checkedAt) {
      final last? => DateTime.now().difference(last),
      null => _kCheckInterval,
    };
    if (age < _kCheckInterval && !age.isNegative) return;

    await _run(all: false);
  }

  void stop() => _stopped = true;

  BooruConfig? get _site =>
      ref.read(booruConfigProvider).firstWhereOrNull((e) => e.id == arg);

  String? get _account => switch (_site) {
    final site? => likesAccountOf(site.auth),
    null => null,
  };

  Future<void> _run({required bool all}) async {
    final site = _site;
    final account = _account;
    if (site == null || account == null || state.running) return;

    _stopped = false;
    state = (running: true, read: 0, failed: false);
    final favorites = ref.read(favoritesProvider(site.auth).notifier);
    final memory = ref.read(likedPostsProvider(account).notifier);
    final known = ref.read(likedPostsProvider(account)).ids;
    final syncSite = ref.read(syncSiteProvider(site));
    memory.startImport();

    final found = <int>{};
    var reachedEnd = false;
    var failed = false;
    try {
      for (var page = 1; all || page <= _kMaxNewPages; page++) {
        if (page > 1) await _wait(syncSite.pace);
        if (_stopped) break;

        var ids = await _read(syncSite, page);
        // Overloaded sites may answer with an empty page, so ask twice.
        if (ids.isEmpty) {
          await _wait(syncSite.pace);
          ids = await _read(syncSite, page);
        }
        if (_stopped) break;

        // Some sites repeat the last page.
        if (found.containsAll(ids)) {
          reachedEnd = true;
          break;
        }
        found.addAll(ids);
        favorites.remember(ids);
        state = (running: true, read: found.length, failed: false);
        if (!all && known.containsAll(ids)) break;
      }
    } catch (e) {
      if (_disposed) return;
      ref
          .read(loggerProvider)
          .error('Likes', 'Import stopped on ${site.name}: ${e.runtimeType}');
      // Some sites refuse pages past their limit, which is all there is.
      failed = found.isEmpty || !all;
    }
    if (_disposed) return;

    // An account without likes looks like a wrong user ID.
    failed |= all && !_stopped && found.isEmpty;
    if (failed || _stopped) {
      state = (
        running: false,
        read: found.length,
        failed: failed && !_stopped,
      );
      return;
    }

    if (!all) {
      memory.finishImport();
    } else {
      // A list that is suddenly much shorter is more likely a problem of the
      // site than thousands of removed likes.
      final isPlausible = reachedEnd && found.length * 2 >= known.length;
      final now = ref.read(likedPostsProvider(account)).ids;
      favorites.finishImport(
        isPlausible
            // Along with what was liked while it ran.
            ? now.removeAll(known.removeAll(found))
            : now,
      );
    }
    state = (running: false, read: found.length, failed: false);
  }

  Future<List<int>> _read(SyncSite site, int page) async {
    for (var tries = 1; ; tries++) {
      try {
        return [for (final item in await site.likes(page)) ?item.postId];
      } on SyncFailure catch (e) {
        final delay = switch (e.reason) {
          SyncFailureReason.rateLimited =>
            e.retryAfter ?? _kRateLimitDelay * tries,
          SyncFailureReason.unavailable => _kRetryDelay * tries,
          SyncFailureReason.unauthorized || SyncFailureReason.rejected => null,
        };
        if (delay == null || tries >= _kMaxTries || _stopped) rethrow;
        await _wait(delay);
      }
    }
  }

  Future<void> _wait(Duration time) => ref.read(syncDelayProvider)(time);
}
