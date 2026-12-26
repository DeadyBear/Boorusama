// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../cache/providers.dart';
import '../../../configs/config/types.dart';

const _kKeyPrefix = 'hidden_posts_';

/// Every site with hidden posts, even ones without a profile now.
Iterable<String> hiddenPostsSitesOf(MiscDataStore store) => [
  for (final key in store.keys)
    if (key.startsWith(_kKeyPrefix)) key.substring(_kKeyPrefix.length),
];

/// Hidden post IDs, keyed by site so profiles of the same site share them.
final hiddenPostsProvider =
    NotifierProvider.family<HiddenPostsNotifier, ISet<int>, String>(
      HiddenPostsNotifier.new,
    );

extension HiddenPostsSiteX on BooruConfigAuth {
  String get hiddenPostsSite => switch (Uri.tryParse(url)) {
    Uri(:final authority) when authority.isNotEmpty => authority.toLowerCase(),
    _ => url,
  };
}

class HiddenPostsNotifier extends FamilyNotifier<ISet<int>, String> {
  String get _key => '$_kKeyPrefix$arg';

  @override
  ISet<int> build(String arg) =>
      _decode(ref.watch(miscDataStoreProvider).get(_key));

  Future<void> hide(int postId) => _save(state.add(postId));

  Future<void> unhide(int postId) => _save(state.remove(postId));

  bool isHidden(int postId) => state.contains(postId);

  Future<void> hideAll(Iterable<int> ids) => _save(state.addAll(ids));

  Future<void> unhideAll(Iterable<int> ids) => _save(state.removeAll(ids));

  Future<void> _save(ISet<int> ids) {
    state = ids;
    return ref.read(miscDataStoreProvider).put(_key, jsonEncode(ids.toList()));
  }

  ISet<int> _decode(String? value) {
    if (value == null) return const ISet.empty();

    try {
      return switch (jsonDecode(value)) {
        final List<dynamic> ids => ids.whereType<int>().toISet(),
        _ => const ISet.empty(),
      };
    } on FormatException {
      return const ISet.empty();
    }
  }
}
