// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../cache/providers.dart';

const kBookmarkOnDownloadKey = 'bookmark_on_download';
const kLikeOnDownloadKey = 'like_on_download';

/// Whether downloaded posts are bookmarked.
final bookmarkOnDownloadProvider =
    NotifierProvider<SaveOnDownloadNotifier, bool>(
      () => SaveOnDownloadNotifier(kBookmarkOnDownloadKey),
    );

/// Whether downloaded posts are added to the account's favorites.
final likeOnDownloadProvider = NotifierProvider<SaveOnDownloadNotifier, bool>(
  () => SaveOnDownloadNotifier(kLikeOnDownloadKey),
);

class SaveOnDownloadNotifier extends Notifier<bool> {
  SaveOnDownloadNotifier(this._key);

  final String _key;

  @override
  bool build() => ref.watch(miscDataStoreProvider).get(_key) != 'false';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref.read(miscDataStoreProvider).put(_key, '$enabled');
  }
}
