// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';

const kRejectedPicturesKey = 'my_lists_rejected_pictures';

/// Posts the user doesn't want as the picture of a tag, by tag. They can still
/// be the picture of another one.
final rejectedPicturesProvider =
    NotifierProvider<RejectedPicturesNotifier, Map<String, Set<String>>>(
      RejectedPicturesNotifier.new,
    );

class RejectedPicturesNotifier extends Notifier<Map<String, Set<String>>> {
  @override
  Map<String, Set<String>> build() {
    final saved = ref.watch(miscDataStoreProvider).get(kRejectedPicturesKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        final Map<String, dynamic> tags => {
          for (final MapEntry(:key, :value) in tags.entries)
            if (value is List) key: value.whereType<String>().toSet(),
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> reject(String tag, String post) => _save({
    ...state,
    tag: {...?state[tag], post},
  });

  Future<void> allow(String tag, String post) => _save({
    ...state,
    tag: {...?state[tag]}..remove(post),
  });

  Future<void> allowAll() => _save(const {});

  Future<void> _save(Map<String, Set<String>> tags) {
    state = {
      for (final MapEntry(:key, :value) in tags.entries)
        if (value.isNotEmpty) key: value,
    };
    return ref
        .read(miscDataStoreProvider)
        .put(
          kRejectedPicturesKey,
          jsonEncode(state.map((tag, posts) => MapEntry(tag, posts.toList()))),
        );
  }
}
