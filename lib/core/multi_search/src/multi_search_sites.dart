// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';

const kMultiSearchSitesKey = 'multi_search_sites';

/// Profiles picked for multi-search, in profile order. All of them by default.
final multiSearchSitesProvider =
    NotifierProvider<MultiSearchSitesNotifier, List<BooruConfig>>(
      MultiSearchSitesNotifier.new,
    );

class MultiSearchSitesNotifier extends Notifier<List<BooruConfig>> {
  @override
  List<BooruConfig> build() {
    final all = ref.watch(booruConfigProvider);
    final saved = _decode(
      ref.watch(miscDataStoreProvider).get(kMultiSearchSitesKey),
    );
    if (saved == null) return all.toList();

    return [
      for (final site in all)
        if (saved.contains(site.id)) site,
    ];
  }

  Future<void> toggle(BooruConfig site) {
    final ids = {for (final e in state) e.id};
    if (!ids.remove(site.id)) ids.add(site.id);

    state = [
      for (final e in ref.read(booruConfigProvider))
        if (ids.contains(e.id)) e,
    ];

    return ref
        .read(miscDataStoreProvider)
        .put(kMultiSearchSitesKey, jsonEncode(ids.toList()));
  }

  Set<int>? _decode(String? value) {
    if (value == null) return null;

    try {
      return switch (jsonDecode(value)) {
        final List<dynamic> ids => ids.whereType<int>().toSet(),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}
