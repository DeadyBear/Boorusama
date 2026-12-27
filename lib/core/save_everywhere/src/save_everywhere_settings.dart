// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';

const kSaveEverywhereKey = 'save_everywhere';

class SaveEverywhereSettings extends Equatable {
  const SaveEverywhereSettings({
    this.siteIds,
    this.likes = true,
    this.bookmarks = true,
    this.automatic = false,
  });

  /// Profiles to save on, or null for all of them.
  final Set<int>? siteIds;
  final bool likes;
  final bool bookmarks;

  /// Whether liking or bookmarking a post on one site saves it on the others.
  final bool automatic;

  bool includes(BooruConfig site) => siteIds?.contains(site.id) ?? true;

  SaveEverywhereSettings copyWith({
    Set<int>? siteIds,
    bool? likes,
    bool? bookmarks,
    bool? automatic,
  }) => SaveEverywhereSettings(
    siteIds: siteIds ?? this.siteIds,
    likes: likes ?? this.likes,
    bookmarks: bookmarks ?? this.bookmarks,
    automatic: automatic ?? this.automatic,
  );

  @override
  List<Object?> get props => [siteIds, likes, bookmarks, automatic];
}

/// Null until the user has seen the options, as saving on other accounts
/// shouldn't come as a surprise.
final saveEverywhereSettingsProvider =
    NotifierProvider<SaveEverywhereSettingsNotifier, SaveEverywhereSettings?>(
      SaveEverywhereSettingsNotifier.new,
    );

class SaveEverywhereSettingsNotifier extends Notifier<SaveEverywhereSettings?> {
  @override
  SaveEverywhereSettings? build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kSaveEverywhereKey));

  Future<void> toggleSite(BooruConfig site) {
    final settings = state ?? const SaveEverywhereSettings();
    final ids = {
      for (final e in ref.read(booruConfigProvider))
        if (settings.includes(e)) e.id,
    };
    if (!ids.remove(site.id)) ids.add(site.id);

    return save(settings.copyWith(siteIds: ids));
  }

  Future<void> save(SaveEverywhereSettings settings) {
    state = settings;
    return ref
        .read(miscDataStoreProvider)
        .put(
          kSaveEverywhereKey,
          jsonEncode({
            'sites': settings.siteIds?.toList(),
            'likes': settings.likes,
            'bookmarks': settings.bookmarks,
            'automatic': settings.automatic,
          }),
        );
  }

  SaveEverywhereSettings? _decode(String? value) {
    if (value == null) return null;

    try {
      return switch (jsonDecode(value)) {
        {
          'sites': final List<dynamic>? sites,
          'likes': final bool likes,
          'bookmarks': final bool bookmarks,
          'automatic': final bool automatic,
        } =>
          SaveEverywhereSettings(
            siteIds: sites?.whereType<int>().toSet(),
            likes: likes,
            bookmarks: bookmarks,
            automatic: automatic,
          ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}
