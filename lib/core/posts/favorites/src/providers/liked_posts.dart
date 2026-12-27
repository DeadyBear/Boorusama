// Dart imports:
import 'dart:async';
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../account_sync/providers.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../cache/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';

const _kKeyPrefix = 'liked_posts_';
const _kSaveDelay = Duration(milliseconds: 500);

/// The account whose likes are remembered on the device. Null for sites that
/// can be asked about a post, or when nobody is logged in.
String? likesAccountOf(BooruConfigAuth auth) => switch (auth) {
  BooruConfigAuth(
    booruType: BooruType.gelbooru || BooruType.gelbooruV2,
    :final login?,
  )
      when login.isNotEmpty =>
    '${Uri.tryParse(auth.url)?.host ?? auth.url}|$login',
  _ => null,
};

/// Every account with remembered likes.
Iterable<String> likesAccountsIn(MiscDataStore store) => [
  for (final key in store.keys)
    if (key.startsWith(_kKeyPrefix)) key.substring(_kKeyPrefix.length),
];

class LikedPosts extends Equatable {
  const LikedPosts({
    this.ids = const ISet.empty(),
    this.complete = false,
    this.checkedAt,
  });

  final ISet<int> ids;

  /// Whether all likes on the site were read once.
  final bool complete;

  /// When the site was last asked for new likes.
  final DateTime? checkedAt;

  Map<String, dynamic> toJson() => {
    'ids': ids.toList(),
    'complete': complete,
    'checkedAt': checkedAt?.toIso8601String(),
  };

  static LikedPosts? fromJson(Object? json) => switch (json) {
    {'ids': final List<dynamic> ids} => LikedPosts(
      ids: ids.whereType<int>().toISet(),
      complete: json['complete'] == true,
      checkedAt: switch (json['checkedAt']) {
        final String date => DateTime.tryParse(date),
        _ => null,
      },
    ),
    _ => null,
  };

  @override
  List<Object?> get props => [ids, complete, checkedAt];
}

/// Remembered likes by account. Changes go through `FavoritesNotifier`.
final likedPostsProvider =
    NotifierProvider.family<LikedPostsNotifier, LikedPosts, String>(
      LikedPostsNotifier.new,
    );

class LikedPostsNotifier extends FamilyNotifier<LikedPosts, String> {
  Timer? _saving;
  final _forgotten = <int>{};

  String get _key => '$_kKeyPrefix$arg';

  @override
  LikedPosts build(String arg) {
    final store = ref.watch(miscDataStoreProvider);
    var latest = _load(store);
    // Saved a little later, as a sync adds many in a row.
    listenSelf((_, next) => latest = next);
    ref.onDispose(() {
      if (_saving == null) return;
      _saving?.cancel();
      _saving = null;
      unawaited(store.put(_key, jsonEncode(latest)));
    });
    return latest;
  }

  LikedPosts _load(MiscDataStore store) {
    final saved = store.get(_key);
    if (saved == null) return LikedPosts(ids: _fromLastSync());

    try {
      return LikedPosts.fromJson(jsonDecode(saved)) ?? const LikedPosts();
    } on FormatException {
      return const LikedPosts();
    }
  }

  /// The last sync read them already.
  ISet<int> _fromLastSync() => {
    for (final site in ref.read(booruConfigProvider))
      if (likesAccountOf(site.auth) == arg)
        ...ref.read(syncStoreProvider).likedPostsOf(site.id),
  }.toISet();

  void add(Iterable<int> ids) {
    final added = state.ids.addAll(ids);
    if (added.length == state.ids.length) return;
    _forgotten.removeAll(ids);
    _update(added);
  }

  void remove(int id) {
    _forgotten.add(id);
    if (state.ids.contains(id)) _update(state.ids.remove(id));
  }

  /// Starts to note what is unliked, for [finishImport].
  void startImport() => _forgotten.clear();

  /// Takes over everything the site listed. Without [ids] only the time is
  /// noted.
  void finishImport({ISet<int>? ids}) => _update(
    ids?.removeAll(_forgotten) ?? state.ids,
    complete: ids != null || state.complete,
    checkedAt: DateTime.now(),
  );

  /// Adds likes of another device.
  Future<void> merge(LikedPosts other) {
    _update(
      state.ids.addAll(other.ids),
      complete: state.complete || other.complete,
      checkedAt: state.checkedAt ?? other.checkedAt,
    );
    _saving?.cancel();
    _saving = null;
    return _save();
  }

  void _update(ISet<int> ids, {bool? complete, DateTime? checkedAt}) {
    state = LikedPosts(
      ids: ids,
      complete: complete ?? state.complete,
      checkedAt: checkedAt ?? state.checkedAt,
    );
    _saving ??= Timer(_kSaveDelay, () {
      _saving = null;
      unawaited(_save());
    });
  }

  Future<void> _save() =>
      ref.read(miscDataStoreProvider).put(_key, jsonEncode(state));
}
