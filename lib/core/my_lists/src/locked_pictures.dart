// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import 'picture_finder.dart';

const kLockedPicturesKey = 'my_lists_locked_pictures';

/// Pictures the user wants to keep, by tag, whatever the settings are.
final lockedPicturesProvider =
    NotifierProvider<LockedPicturesNotifier, Map<String, SitePicture>>(
      LockedPicturesNotifier.new,
    );

class LockedPicturesNotifier extends Notifier<Map<String, SitePicture>> {
  @override
  Map<String, SitePicture> build() {
    final saved = ref.watch(miscDataStoreProvider).get(kLockedPicturesKey);
    try {
      return switch (saved == null ? null : jsonDecode(saved)) {
        final Map<String, dynamic> tags => {
          for (final MapEntry(:key, :value) in tags.entries)
            if (decodePicture(value) case final picture?) key: picture,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> lock(String tag, SitePicture picture) =>
      _save({...state, tag: picture});

  Future<void> unlock(Iterable<String> tags) =>
      _save({...state}..removeWhere((tag, _) => tags.contains(tag)));

  Future<void> _save(Map<String, SitePicture> pictures) {
    state = pictures;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kLockedPicturesKey,
          jsonEncode(
            pictures.map((tag, e) => MapEntry(tag, encodePicture(e))),
          ),
        );
  }
}
