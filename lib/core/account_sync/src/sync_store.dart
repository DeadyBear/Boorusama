// Dart imports:
import 'dart:convert';

// Project imports:
import '../../cache/providers.dart';
import 'sync_job.dart';
import 'sync_site.dart';

const _kChunks = 64;
const _kWorkChunkSize = 200;

/// How long a site is trusted not to have an image before asking again.
const _kMissingDays = 14;

/// An image to copy, and what for.
typedef SyncWork = ({SyncItem item, bool like, bool bookmark});

/// Saves a sync in small pieces, so noting progress stays cheap.
class SyncStore {
  SyncStore(this._store);

  final MiscDataStore _store;

  static const _jobKey = 'account_sync_job';

  SyncJob? loadJob() {
    try {
      return switch (_read(_jobKey)) {
        final Map<String, dynamic> json => SyncJob.fromJson(json),
        _ => null,
      };
    } catch (_) {
      // Written by another version of the app.
      return null;
    }
  }

  Future<void> saveJob(SyncJob job) => _write(_jobKey, job.toJson());

  Future<void> saveLikes(int site, int page, List<SyncItem> items) =>
      _write('account_sync_likes_${site}_$page', items.map(_encode).toList());

  List<SyncItem> loadLikes(int site, int pages) => [
    for (var page = 1; page <= pages; page++)
      for (final item in _list('account_sync_likes_${site}_$page'))
        _decode(item),
  ];

  /// Whether a post was among the likes the last sync read.
  bool hadLike(int site, int postId) {
    for (var page = 1; ; page++) {
      final items = _list('account_sync_likes_${site}_$page');
      if (items.isEmpty) return false;
      if (items.any((item) => _decode(item).postId == postId)) return true;
    }
  }

  Future<void> saveWork(int step, List<SyncWork> work) async {
    for (var i = 0; i * _kWorkChunkSize < work.length; i++) {
      await _write('account_sync_work_${step}_$i', [
        for (final (:item, :like, :bookmark)
            in work.skip(i * _kWorkChunkSize).take(_kWorkChunkSize))
          [..._encode(item), if (like) 1 else 0, if (bookmark) 1 else 0],
      ]);
    }
  }

  List<SyncWork> loadWork(int step, int total) => [
    for (var i = 0; i * _kWorkChunkSize < total; i++)
      for (final item in _list('account_sync_work_${step}_$i'))
        (item: _decode(item), like: item[2] == 1, bookmark: item[3] == 1),
  ];

  /// Null if it was never looked up, empty if the post has none.
  String? md5Of(int site, int postId) =>
      _map(_md5Key(site, postId))['$postId'] as String?;

  Future<void> saveMd5(int site, int postId, String? md5) =>
      _put(_md5Key(site, postId), '$postId', md5 ?? '');

  bool isMissing(int site, String md5, DateTime now) =>
      switch (_map(_missingKey(site, md5))[md5]) {
        final int day => _dayOf(now) - day < _kMissingDays,
        _ => false,
      };

  Future<void> saveMissing(int site, String md5, DateTime now) =>
      _put(_missingKey(site, md5), md5, _dayOf(now));

  String _md5Key(int site, int postId) =>
      'account_sync_md5_${site}_${postId % _kChunks}';

  String _missingKey(int site, String md5) =>
      'account_sync_missing_${site}_${int.parse(md5.substring(0, 2), radix: 16) % _kChunks}';

  int _dayOf(DateTime time) =>
      time.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  List<Object?> _encode(SyncItem item) => [item.postId, item.md5];

  SyncItem _decode(List<dynamic> item) =>
      (postId: item[0] as int?, md5: item[1] as String?);

  Iterable<List<dynamic>> _list(String key) => switch (_read(key)) {
    final List<dynamic> list => list.cast<List<dynamic>>(),
    _ => const [],
  };

  Map<String, dynamic> _map(String key) => switch (_read(key)) {
    final Map<String, dynamic> map => map,
    _ => const {},
  };

  Future<void> _put(String key, String field, Object value) =>
      _write(key, {..._map(key), field: value});

  Object? _read(String key) => switch (_store.get(key)) {
    final value? when value.isNotEmpty => jsonDecode(value),
    _ => null,
  };

  Future<void> _write(String key, Object value) =>
      _store.put(key, jsonEncode(value));
}
