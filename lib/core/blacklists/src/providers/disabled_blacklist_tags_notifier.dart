// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../cache/providers.dart';

const kDisabledBlacklistTagsKey = 'disabled_blacklist_tags';

/// Blacklisted tags the user turned off in a listing. They stay off on every
/// site until turned on again.
final disabledBlacklistTagsProvider =
    NotifierProvider<DisabledBlacklistTagsNotifier, Set<String>>(
      DisabledBlacklistTagsNotifier.new,
    );

class DisabledBlacklistTagsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kDisabledBlacklistTagsKey));

  Future<void> enable(Iterable<String> tags) =>
      _save(state.difference(tags.toSet()));

  Future<void> disable(Iterable<String> tags) => _save({...state, ...tags});

  Future<void> _save(Set<String> tags) async {
    if (tags.length == state.length && tags.containsAll(state)) return;

    state = tags;
    await ref
        .read(miscDataStoreProvider)
        .put(kDisabledBlacklistTagsKey, jsonEncode(tags.toList()));
  }

  Set<String> _decode(String? value) {
    if (value == null) return const {};

    try {
      return switch (jsonDecode(value)) {
        final List<dynamic> tags => tags.whereType<String>().toSet(),
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }
}
