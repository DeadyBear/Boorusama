// Dart imports:
import 'dart:async';
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';

const kBookmarkCheckKey = 'bookmark_check';

/// What to ask sites when checking where an image is saved.
class BookmarkCheckSettings extends Equatable {
  const BookmarkCheckSettings({this.likes = true, this.excluded = const {}});

  factory BookmarkCheckSettings.fromJson(Object? json) => switch (json) {
    final Map<String, dynamic> json => BookmarkCheckSettings(
      likes: json['likes'] != false,
      excluded: switch (json['excluded']) {
        final List<dynamic> hosts => hosts.whereType<String>().toSet(),
        _ => const {},
      },
    ),
    _ => const BookmarkCheckSettings(),
  };

  final bool likes;

  /// Hosts that aren't asked. New sites are, until they are turned off.
  final Set<String> excluded;

  Map<String, dynamic> toJson() => {
    'likes': likes,
    'excluded': excluded.toList(),
  };

  @override
  List<Object?> get props => [likes, excluded];
}

final bookmarkCheckSettingsProvider =
    NotifierProvider<BookmarkCheckSettingsNotifier, BookmarkCheckSettings>(
      BookmarkCheckSettingsNotifier.new,
    );

class BookmarkCheckSettingsNotifier extends Notifier<BookmarkCheckSettings> {
  @override
  BookmarkCheckSettings build() {
    final saved = ref.watch(miscDataStoreProvider).get(kBookmarkCheckKey);
    if (saved == null) return const BookmarkCheckSettings();

    try {
      return BookmarkCheckSettings.fromJson(jsonDecode(saved));
    } on FormatException {
      return const BookmarkCheckSettings();
    }
  }

  void setLikes({required bool enabled}) => _save(
    BookmarkCheckSettings(likes: enabled, excluded: state.excluded),
  );

  void setSite(String host, {required bool enabled}) => _save(
    BookmarkCheckSettings(
      likes: state.likes,
      excluded: enabled
          ? state.excluded.difference({host})
          : {...state.excluded, host},
    ),
  );

  void _save(BookmarkCheckSettings value) {
    state = value;
    unawaited(
      ref.read(miscDataStoreProvider).put(kBookmarkCheckKey, jsonEncode(value)),
    );
  }
}
