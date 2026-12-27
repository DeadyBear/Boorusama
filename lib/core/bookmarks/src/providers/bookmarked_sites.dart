// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../cache/providers.dart';
import '../../../multi_search/types.dart';
import '../data/providers.dart';
import '../types/bookmark_repository.dart';
import 'bookmark_provider.dart';

const kMarkOtherBookmarksKey = 'mark_bookmarks_of_other_sites';

/// Many bookmarks can be added in a row, such as by a sync.
const _kSettleTime = Duration(milliseconds: 400);

/// Whether listings mark images that are bookmarked on another site.
final markOtherBookmarksProvider =
    NotifierProvider<MarkOtherBookmarksNotifier, bool>(
      MarkOtherBookmarksNotifier.new,
    );

class MarkOtherBookmarksNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(miscDataStoreProvider).get(kMarkOtherBookmarksKey) != 'false';

  Future<void> set({required bool enabled}) {
    state = enabled;
    return ref
        .read(miscDataStoreProvider)
        .put(kMarkOtherBookmarksKey, '$enabled');
  }
}

/// Hosts of the sites each image is bookmarked on, by MD5.
final bookmarkedSitesProvider = FutureProvider<Map<String, Set<String>>>((
  ref,
) async {
  ref.watch(bookmarkProvider);

  final settled = Completer<bool>();
  final timer = Timer(_kSettleTime, () => settled.complete(true));
  ref.onDispose(() {
    timer.cancel();
    if (!settled.isCompleted) settled.complete(false);
  });
  if (!await settled.future) return const {};

  final repo = await ref.read(bookmarkRepoProvider.future);
  final bookmarks = await repo.getAllBookmarksOrEmpty(
    imageUrlResolver: (booruId) =>
        ref.read(bookmarkUrlResolverProvider(booruId)),
  );

  final sites = <String, Set<String>>{};
  for (final bookmark in bookmarks) {
    if (parseMd5(bookmark.md5) case final md5?) {
      (sites[md5] ??= {}).add(siteHostOf(bookmark.sourceUrl));
    }
  }
  return sites;
});

/// The site a link leads to, the same for every page of it.
String siteHostOf(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host.isEmpty) return url;
  return host.startsWith('www.') ? host.substring(4) : host;
}
