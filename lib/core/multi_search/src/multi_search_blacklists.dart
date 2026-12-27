// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../blacklists/providers.dart';
import '../../cache/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../configs/search/types.dart';
import '../../posts/hidden/providers.dart';
import 'multi_search_sites.dart';

const kMultiSearchBlacklistsKey = 'multi_search_blacklists';

/// A blacklist that can be turned on or off for multi-search.
sealed class MultiSearchBlacklist extends Equatable {
  const MultiSearchBlacklist();

  /// Key the choice is saved under.
  String get id;

  @override
  List<Object?> get props => [id];
}

/// Artists hidden with the hide artist button. They are saved in the global
/// blacklist, but hiding one should work without the rest of that list.
class HiddenArtistsBlacklist extends MultiSearchBlacklist {
  const HiddenArtistsBlacklist();

  @override
  String get id => 'hidden_artists';
}

class GlobalBlacklist extends MultiSearchBlacklist {
  const GlobalBlacklist();

  @override
  String get id => 'global';
}

/// The blacklist saved on the user's account of a site.
class AccountBlacklist extends MultiSearchBlacklist {
  const AccountBlacklist(this.site);

  final BooruConfig site;

  @override
  String get id => 'account:${site.id}';

  @override
  List<Object?> get props => [id, site.auth];
}

/// The blacklist in the search settings of a profile.
class ProfileBlacklist extends MultiSearchBlacklist {
  const ProfileBlacklist(this.site);

  final BooruConfig site;

  @override
  String get id => 'profile:${site.id}';

  @override
  List<Object?> get props => [id, site.blacklistConfigs];
}

/// The lists the user turned on or off, by [MultiSearchBlacklist.id]. The
/// others follow the searched sites and their profile settings.
final multiSearchBlacklistChoicesProvider =
    NotifierProvider<MultiSearchBlacklistChoicesNotifier, Map<String, bool>>(
      MultiSearchBlacklistChoicesNotifier.new,
    );

class MultiSearchBlacklistChoicesNotifier extends Notifier<Map<String, bool>> {
  @override
  Map<String, bool> build() =>
      _decode(ref.watch(miscDataStoreProvider).get(kMultiSearchBlacklistsKey));

  Future<void> set(MultiSearchBlacklist list, {required bool enabled}) {
    state = {...state, list.id: enabled};
    return ref
        .read(miscDataStoreProvider)
        .put(kMultiSearchBlacklistsKey, jsonEncode(state));
  }

  Map<String, bool> _decode(String? value) {
    if (value == null) return const {};

    try {
      return switch (jsonDecode(value)) {
        final Map<String, dynamic> choices => {
          for (final MapEntry(:key, :value) in choices.entries)
            if (value is bool) key: value,
        },
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }
}

final multiSearchBlacklistsProvider = Provider<List<MultiSearchBlacklist>>(
  (ref) => [
    const HiddenArtistsBlacklist(),
    const GlobalBlacklist(),
    for (final site in ref.watch(booruConfigProvider)) ...[
      AccountBlacklist(site),
      ProfileBlacklist(site),
    ],
  ],
);

final multiSearchBlacklistEnabledProvider =
    Provider.family<bool, MultiSearchBlacklist>((ref, list) {
      final choice = ref.watch(
        multiSearchBlacklistChoicesProvider.select((value) => value[list.id]),
      );
      if (choice != null) return choice;

      bool searched(BooruConfig site) => ref.watch(
        multiSearchSitesProvider.select(
          (sites) => sites.any((e) => e.id == site.id),
        ),
      );

      return switch (list) {
        HiddenArtistsBlacklist() || GlobalBlacklist() => true,
        AccountBlacklist(:final site) =>
          searched(site) && !_replacesOthers(site.blacklistConfigs),
        ProfileBlacklist(:final site) =>
          searched(site) && (site.blacklistConfigs?.enable ?? false),
      };
    });

bool _replacesOthers(BlacklistConfigs? configs) =>
    configs != null &&
    configs.enable &&
    BlacklistCombinationMode.fromString(configs.combinationMode) ==
        BlacklistCombinationMode.replace;

final multiSearchBlacklistTagsProvider =
    FutureProvider.family<Set<String>, MultiSearchBlacklist>((ref, list) async {
      Future<Set<String>> global() async => {
        for (final tag in await ref.watch(globalBlacklistedTagsProvider.future))
          tag.name,
      };

      switch (list) {
        case HiddenArtistsBlacklist():
          final artists = ref.watch(hiddenArtistNamesProvider);
          return (await global()).where(artists.contains).toSet();
        case GlobalBlacklist():
          final artists = ref.watch(hiddenArtistNamesProvider);
          return (await global()).where((e) => !artists.contains(e)).toSet();
        case AccountBlacklist(:final site):
          return ref
              .watch(blacklistTagsRefRepoProvider(site.auth))
              .getBlacklistedTags(site.auth);
        case ProfileBlacklist(:final site):
          return queryAsList(site.blacklistConfigs?.blacklistedTags).toSet();
      }
    });

/// Tags hidden in multi-search, from every list that is turned on.
final multiSearchBlacklistedTagsProvider = FutureProvider<Set<String>>((
  ref,
) async {
  final lists = [
    for (final list in ref.watch(multiSearchBlacklistsProvider))
      if (ref.watch(multiSearchBlacklistEnabledProvider(list))) list,
  ];

  // A site that is down shouldn't turn off the other lists.
  Future<Set<String>> load(MultiSearchBlacklist list) async {
    try {
      return await ref.watch(multiSearchBlacklistTagsProvider(list).future);
    } on Exception {
      return const {};
    }
  }

  final tags = await Future.wait(lists.map(load).toList());
  return tags.expand((e) => e).toSet();
});
