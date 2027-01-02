// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import 'picture_settings.dart';

const kTagQueriesKey = 'my_lists_tag_queries';

/// Searches for the pictures of single titles and characters, by tag.
final tagQueriesProvider =
    NotifierProvider<TagQueriesNotifier, Map<String, String>>(
      TagQueriesNotifier.new,
    );

class TagQueriesNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    final saved = ref.watch(miscDataStoreProvider).get(kTagQueriesKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        final Map<String, dynamic> queries => {
          for (final MapEntry(:key, :value) in queries.entries)
            if (value is String) key: value,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  /// Null goes back to the settings for every picture.
  Future<void> set(String tag, String? query) {
    state = {...state}..remove(tag);
    if (query != null) state = {...state, tag: query};
    return ref
        .read(miscDataStoreProvider)
        .put(kTagQueriesKey, jsonEncode(state));
  }
}

/// The settings for the picture of one tag.
final tagPictureSettingsProvider = Provider.family<PictureSettings, String>((
  ref,
  tag,
) {
  final settings = ref.watch(pictureSettingsProvider);
  final query = ref.watch(tagQueriesProvider.select((e) => e[tag]));

  return query == null
      ? settings
      : settings.copyWith(usesQuery: true, query: query);
});
