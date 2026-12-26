// Dart imports:
import 'dart:async';
import 'dart:math';

// Project imports:
import '../../posts/post/types.dart';
import 'sync_job.dart';
import 'sync_site.dart';
import 'sync_store.dart';

/// Waits after rate limits and outages, longer each time in a row.
const _kBackoff = [
  Duration(minutes: 1),
  Duration(minutes: 2),
  Duration(minutes: 5),
  Duration(minutes: 10),
  Duration(minutes: 15),
  Duration(minutes: 30),
];

const _kMaxSlowdowns = 4;

/// Refused likes in a row before it's likely not about the posts.
const _kMaxRefusals = 5;

/// Copies likes and bookmarks between two sites, one request at a time.
///
/// Progress is saved after every image and page, so a run can end anywhere and
/// a new one carries on from the same place.
class SyncRunner {
  SyncRunner({
    required SyncJob job,
    required this.sites,
    required this.store,
    required this.onChanged,
    this.now = DateTime.now,
    this.delay = _delay,
  }) : _job = job;

  static Future<void> _delay(Duration duration) => Future.delayed(duration);

  /// Both sites by profile ID.
  final Map<int, SyncSite> sites;
  final SyncStore store;
  final void Function(SyncJob job) onChanged;
  final DateTime Function() now;
  final Future<void> Function(Duration duration) delay;

  SyncJob _job;
  var _stopped = false;
  final _wake = Completer<void>();
  final _lastRequest = <int, DateTime>{};
  var _refusals = 0;

  /// Stops before the next request. One in flight is finished and saved.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _wake.complete();
  }

  Future<void> run() async {
    try {
      while (true) {
        final step = _job.currentStep;
        if (step == null) break;

        switch (step.kind) {
          case SyncStepKind.listLikes:
            await _listLikes(step);
          case SyncStepKind.copy:
            await _copy(step);
        }
        await _save(
          _job.copyWith(step: _job.step + 1, position: 0, total: () => null),
        );
      }
      await _save(
        _job.copyWith(status: SyncStatus.finished, waitUntil: () => null),
      );
    } on _Stopped {
      await _pause(SyncPause.user);
    } on _Paused catch (e) {
      await _pause(e.reason, site: e.site);
    }
  }

  Future<void> _listLikes(SyncStep step) async {
    final site = sites[step.from]!;
    final seen = {
      for (final item in store.loadLikes(site.id, _job.position)) item.postId,
    };

    while (true) {
      final page = _job.position + 1;
      List<SyncItem> items;
      try {
        items = await _request(site, () => site.likes(page));
        // Overloaded sites may answer with an empty page, so ask twice.
        if (items.isEmpty) {
          items = await _request(site, () => site.likes(page));
        }
      } on SyncFailure {
        // Sites refuse pages past their limit. The first one has to work.
        if (page == 1) {
          throw _Paused(SyncPause.siteTrouble, site: site.id);
        }
        break;
      }
      // Some sites repeat the last page.
      if (items.every((e) => seen.contains(e.postId))) break;

      seen.addAll(items.map((e) => e.postId));
      await store.saveLikes(site.id, page, items);
      await _save(
        _job.copyWith(position: page, pages: {..._job.pages, site.id: page}),
      );
    }
  }

  Future<void> _copy(SyncStep step) async {
    final from = sites[step.from]!;
    final to = sites[step.to]!;

    final targetLikes = store.loadLikes(to.id, _job.pages[to.id] ?? 0);
    final likedIds = {for (final item in targetLikes) ?item.postId};
    final likedMd5s = {
      for (final item in targetLikes) ?_knownMd5(to, item),
    };
    final targetBookmarks = _job.bookmarks
        ? await to.bookmarks()
        : const <SyncItem>[];
    final bookmarkedIds = {for (final item in targetBookmarks) ?item.postId};
    final bookmarkedMd5s = {
      for (final item in targetBookmarks) ?_knownMd5(to, item),
    };

    final List<SyncWork> work;
    if (_job.total case final total?) {
      work = store.loadWork(_job.step, total);
    } else {
      work = await _planWork(from);
      await store.saveWork(_job.step, work);
      await _save(_job.copyWith(total: () => work.length));
    }

    while (_job.position < work.length) {
      final batch = work.skip(_job.position).take(to.lookupBatchSize).toList();

      final md5s = <String?>[
        for (final (:item, like: _, bookmark: _) in batch)
          await _md5Of(from, item),
      ];

      ({bool like, bool bookmark}) neededFor(int i) => (
        like: batch[i].like && !likedMd5s.contains(md5s[i]),
        bookmark: batch[i].bookmark && !bookmarkedMd5s.contains(md5s[i]),
      );

      final lookups = {
        for (final (i, md5) in md5s.indexed)
          if (md5 != null)
            if (neededFor(i) case (:final like, :final bookmark)
                when like || bookmark)
              if (!store.isMissing(to.id, md5, now())) md5,
      }.toList();

      final found = await _find(to, lookups);

      for (final (i, md5) in md5s.indexed) {
        var counts = const SyncCounts();
        final needed = neededFor(i);

        if (md5 == null) {
          counts = const SyncCounts(withoutMd5: 1);
        } else if (!needed.like && !needed.bookmark) {
          counts = const SyncCounts(alreadyThere: 1);
        } else if (found == null && lookups.contains(md5)) {
          counts = const SyncCounts(failed: 1);
        } else if (found?[md5] case final post?) {
          await store.saveMd5(to.id, post.id, md5);
          final like = needed.like && !likedIds.contains(post.id);
          final bookmark = needed.bookmark && !bookmarkedIds.contains(post.id);

          if (like) counts += await _like(to, post);
          if (bookmark) {
            await to.bookmark(post);
            counts += const SyncCounts(bookmarked: 1);
          }
          if (!like && !bookmark) counts = const SyncCounts(alreadyThere: 1);

          if (batch[i].like) likedMd5s.add(md5);
          if (batch[i].bookmark) bookmarkedMd5s.add(md5);
        } else {
          counts = const SyncCounts(missing: 1);
        }

        await _save(
          _job.copyWith(
            position: _job.position + 1,
            counts: _job.counts + counts,
          ),
        );
        _checkStopped();
      }
    }
  }

  /// Merges likes and bookmarks, so each image is only looked up once.
  Future<List<SyncWork>> _planWork(SyncSite from) async {
    final work = <Object, SyncWork>{};

    void add(SyncItem item, {bool like = false, bool bookmark = false}) {
      final key = item.postId ?? item.md5;
      if (key == null) return;

      final known = work[key];
      work[key] = (
        item: (
          postId: item.postId,
          md5: item.md5 ?? known?.item.md5,
        ),
        like: like || (known?.like ?? false),
        bookmark: bookmark || (known?.bookmark ?? false),
      );
    }

    if (_job.likes) {
      for (final item in store.loadLikes(from.id, _job.pages[from.id] ?? 0)) {
        add(item, like: true);
      }
    }
    if (_job.bookmarks) {
      for (final item in await from.bookmarks()) {
        add(item, bookmark: true);
      }
    }

    return work.values.toList();
  }

  String? _knownMd5(SyncSite site, SyncItem item) =>
      item.md5 ??
      switch (item.postId) {
        final id? => switch (store.md5Of(site.id, id)) {
          null || '' => null,
          final md5 => md5,
        },
        null => null,
      };

  Future<String?> _md5Of(SyncSite site, SyncItem item) async {
    if (_knownMd5(site, item) case final md5?) return md5;

    final id = item.postId;
    if (id == null || store.md5Of(site.id, id) != null) return null;

    try {
      final md5 = await _request(site, () => site.md5Of(id));
      await store.saveMd5(site.id, id, md5);
      return md5;
    } on SyncFailure {
      return null;
    }
  }

  /// Null if the site can't answer.
  Future<Map<String, Post>?> _find(SyncSite site, List<String> md5s) async {
    if (md5s.isEmpty) return const {};

    final Map<String, Post> found;
    try {
      found = await _request(site, () => site.findByMd5(md5s));
    } on SyncFailure {
      return null;
    }
    for (final md5 in md5s) {
      if (!found.containsKey(md5)) {
        await store.saveMissing(site.id, md5, now());
      }
    }
    return found;
  }

  Future<SyncCounts> _like(SyncSite site, Post post) async {
    try {
      await _request(site, () => site.like(post));
      _refusals = 0;
      return const SyncCounts(liked: 1);
    } on SyncFailure {
      if (++_refusals >= _kMaxRefusals) {
        _refusals = 0;
        throw _Paused(SyncPause.likesRefused, site: site.id);
      }
      return const SyncCounts(failed: 1);
    }
  }

  /// Makes one request at the site's pace, and waits out temporary trouble.
  ///
  /// Only throws [SyncFailure] if this very request can't work.
  Future<T> _request<T>(SyncSite site, Future<T> Function() send) async {
    for (var attempt = 0; ; attempt++) {
      await _waitForTurn(site);

      try {
        final result = await send();
        _lastRequest[site.id] = now();
        if (_job.status == SyncStatus.waiting) {
          await _save(
            _job.copyWith(
              status: SyncStatus.running,
              waitUntil: () => null,
              troubleSite: () => null,
            ),
          );
        }
        return result;
      } on SyncFailure catch (e) {
        _lastRequest[site.id] = now();
        switch (e.reason) {
          case SyncFailureReason.rejected:
            rethrow;
          case SyncFailureReason.unauthorized:
            throw _Paused(SyncPause.unauthorized, site: site.id);
          case SyncFailureReason.unavailable || SyncFailureReason.rateLimited:
            if (attempt >= _kBackoff.length) {
              throw _Paused(SyncPause.siteTrouble, site: site.id);
            }
            await _backOff(site, e, _kBackoff[attempt]);
        }
      }
    }
  }

  Future<void> _backOff(
    SyncSite site,
    SyncFailure failure,
    Duration backoff,
  ) async {
    final wait = switch (failure.retryAfter) {
      final asked? when asked > backoff => asked,
      _ => backoff,
    };
    final slowdowns = _job.slowdowns[site.id] ?? 0;

    await _save(
      _job.copyWith(
        status: SyncStatus.waiting,
        troubleSite: () => site.id,
        waitUntil: () => now().add(wait),
        slowdowns: failure.reason == SyncFailureReason.rateLimited
            ? {
                ..._job.slowdowns,
                site.id: min(slowdowns + 1, _kMaxSlowdowns),
              }
            : null,
      ),
    );
  }

  Future<void> _waitForTurn(SyncSite site) async {
    _checkStopped();

    if (_job.waitUntil case final until?) {
      await _sleep(until.difference(now()));
    }

    final pace = site.pace * (1 << (_job.slowdowns[site.id] ?? 0));
    if (_lastRequest[site.id] case final last?) {
      await _sleep(pace - now().difference(last));
    }
  }

  Future<void> _sleep(Duration duration) async {
    if (duration > Duration.zero) {
      await Future.any([delay(duration), _wake.future]);
    }
    _checkStopped();
  }

  void _checkStopped() {
    if (_stopped) throw const _Stopped();
  }

  Future<void> _pause(SyncPause reason, {int? site}) => _save(
    _job.copyWith(
      status: SyncStatus.paused,
      pause: () => reason,
      troubleSite: () => site,
    ),
  );

  Future<void> _save(SyncJob job) async {
    _job = job;
    await store.saveJob(job);
    onChanged(job);
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

class _Paused implements Exception {
  const _Paused(this.reason, {required this.site});

  final SyncPause reason;
  final int site;
}
