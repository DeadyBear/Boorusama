// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';

// Project imports:
import '../../../../../foundation/loggers.dart';
import '../../../../bookmarks/providers.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../posts/post/types.dart';
import '../../../../router.dart';
import '../../../../save_everywhere/providers.dart';
import 'save_on_download.dart';

final downloadedPostSaverProvider =
    Provider.family<DownloadedPostSaver, BooruConfigAuth>(
      DownloadedPostSaver.new,
    );

/// Bookmarks downloaded posts and adds them to the account's favorites, unless
/// the user turned that off.
class DownloadedPostSaver {
  const DownloadedPostSaver(this._ref, this._auth);

  final Ref _ref;
  final BooruConfigAuth _auth;

  Future<void> save(List<Post> posts) async {
    final bookmarks = _ref.read(bookmarkOnDownloadProvider);
    final likes = _ref.read(likeOnDownloadProvider);
    if (posts.isEmpty || (!bookmarks && !likes)) return;

    if (bookmarks) {
      try {
        await _ref
            .read(bookmarkProvider.notifier)
            .addBookmarks(
              _auth,
              posts,
              onError: () => _showError((t) => t.bookmark.failed_to_add),
            );
      } catch (e) {
        _logError('Failed to bookmark a downloaded post', e);
      }
    }

    if (likes && !await _favoriteAll(posts)) {
      _showError((t) => t.favorites.update.failure);
    }

    _ref
        .read(saveEverywhereProvider)
        .onSaved(
          _auth,
          posts,
          likes: likes,
          bookmarks: bookmarks,
        );
  }

  Future<bool> _favoriteAll(List<Post> posts) async {
    var success = true;

    for (final post in posts) {
      try {
        final added = await _ref
            .read(booruEngineRegistryProvider)
            .getRepository(_auth.booruType)
            ?.addToFavorites(_ref, _auth, post);
        if (added == false) success = false;
      } catch (e) {
        _logError('Failed to favorite a downloaded post', e);
        success = false;
      }
    }

    return success;
  }

  void _logError(String message, Object error) => _ref
      .read(loggerProvider)
      .error('Download', '$message: ${error.runtimeType}');

  void _showError(String Function(Translations t) message) {
    final context = _ref
        .read(appNavigationProvider)
        .navigatorKey
        .currentContext;
    if (context == null || !context.mounted) return;

    Kurumi.showErrorToast(context, message(context.t));
  }
}
