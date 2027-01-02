// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../images/manual_loading.dart';
import '../../../foundation/info/package_info.dart';
import '../../blacklists/providers.dart';
import '../../bookmarks/providers.dart';
import '../../bookmarks/src/providers/local_providers.dart';
import '../../cache/providers.dart';
import '../../downloads/downloader/providers.dart';
import '../../following/providers.dart';
import '../../multi_search/providers.dart';
import '../../multi_search/types.dart';
import '../../multi_search/widgets.dart';
import '../../my_lists/providers.dart';
import '../../my_lists/src/picture_tile.dart';
import '../../posts/listing/providers.dart';
import '../../save_everywhere/providers.dart';
import '../utils/json_handler.dart';
import '../widgets/backup_restore_tile.dart';
import 'json_source.dart';

const kChoicesBackupVersion = 1;

/// Choices that are saved apart from the settings, and who reads them.
///
/// The SauceNAO key and the MyAnimeList client ID are left out on purpose, as
/// backups may be shared.
final Map<String, ProviderOrFamily> _choices = {
  kMultiSearchSitesKey: multiSearchSitesProvider,
  kMultiSearchBlacklistsKey: multiSearchBlacklistChoicesProvider,
  kMultiSearchMetatagsKey: multiSearchMetatagEditsProvider,
  kMultiSearchThumbnailActionsKey: multiSearchThumbnailActionsProvider,
  kMultiSearchTranslationKey: translationSettingsProvider,
  kFindBiggerCopiesKey: findBiggerCopiesProvider,
  kBookmarkOnDownloadKey: bookmarkOnDownloadProvider,
  kLikeOnDownloadKey: likeOnDownloadProvider,
  kOriginalThumbnailsKey: originalThumbnailsProvider,
  kManualImageLoadingKey: manualImageLoadingProvider,
  kMergeBookmarksKey: mergeBookmarksProvider,
  kMarkOtherBookmarksKey: markOtherBookmarksProvider,
  kBookmarkCheckKey: bookmarkCheckSettingsProvider,
  kSaveEverywhereKey: saveEverywhereSettingsProvider,
  kFollowingFeedKey: followingSettingsProvider,
  kDismissedArtistsKey: dismissedArtistsProvider,
  kDisabledBlacklistTagsKey: disabledBlacklistTagsProvider,
  kMyListsKey: myListsProvider,
  kMyListsFilterKey: myListsFilterProvider,
  kListFavoritesKey: listFavoritesProvider,
  kThumbnailViewKey: thumbnailViewProvider,
  kPictureSettingsKey: pictureSettingsProvider,
  kRejectedPicturesKey: rejectedPicturesProvider,
  kLockedPicturesKey: lockedPicturesProvider,
  kTagQueriesKey: tagQueriesProvider,
  kWallColumnsKey: wallColumnsProvider,
};

class ChoicesBackupSource extends JsonBackupSource<Map<String, String>> {
  ChoicesBackupSource(Ref ref)
    : super(
        id: 'choices',
        priority: 3,
        version: kChoicesBackupVersion,
        appVersion: ref.read(appVersionProvider),
        dataGetter: () async {
          final store = ref.read(miscDataStoreProvider);

          return {
            for (final key in _choices.keys) key: ?store.get(key),
          };
        },
        executor: (data, _) async {
          final store = ref.read(miscDataStoreProvider);
          for (final MapEntry(:key, :value) in data.entries) {
            await store.put(key, value);
          }
          data.keys.map((key) => _choices[key]!).forEach(ref.invalidate);
        },
        handler: SingleHandler<Map<String, String>>(
          parser: _parse,
          encoder: (data) => {
            for (final MapEntry(:key, :value) in data.entries)
              key: jsonDecode(value),
          },
        ),
        ref: ref,
      );

  @override
  String get displayName => 'My lists, multi-search and following';

  @override
  Widget buildTile(BuildContext context) => DefaultBackupTile(
    source: this,
    title: displayName,
    icon: KurumiIcons.options.data,
  );
}

Map<String, String> _parse(Map<String, dynamic> json) {
  final data = {
    for (final MapEntry(:key, :value) in json.entries)
      // Newer versions may have more of them.
      if (_choices.containsKey(key)) key: jsonEncode(value),
  };
  if (data.isEmpty && json.isNotEmpty) {
    throw const FormatException('Not a backup of choices');
  }
  return data;
}
