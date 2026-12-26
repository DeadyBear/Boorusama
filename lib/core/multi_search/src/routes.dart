// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/cupertino.dart';

// Project imports:
import '../../posts/listing/providers.dart';
import '../../router.dart';
import 'multi_search_details_page.dart';
import 'multi_search_page.dart';
import 'multi_search_post.dart';

typedef _DetailsExtra = ({
  PostGridController<MultiSearchPost> controller,
  int index,
  String? thumbnailUrl,
});

final multiSearchRoutes = GoRoute(
  path: 'multi_search',
  name: '/multi_search',
  pageBuilder: genericMobilePageBuilder(
    builder: (context, state) => MultiSearchPage(
      initialQuery: state.uri.queryParameters[kInitialQueryKey],
    ),
  ),
  routes: [
    GoRoute(
      path: 'details',
      name: '/multi_search/details',
      pageBuilder: (context, state) => CupertinoPage(
        key: state.pageKey,
        name: state.name,
        child: switch (castOrNull<_DetailsExtra>(state.extra)) {
          null => const InvalidPage(message: 'Invalid multi-search post'),
          final extra => MultiSearchDetailsPage(
            controller: extra.controller,
            initialIndex: extra.index,
            initialThumbnailUrl: extra.thumbnailUrl,
          ),
        },
      ),
    ),
  ],
);

void goToMultiSearchPage(WidgetRef ref, {String? query}) {
  ref.router.push(
    Uri(
      path: '/multi_search',
      queryParameters: query != null ? {kInitialQueryKey: query} : null,
    ).toString(),
  );
}

void goToMultiSearchDetailsPage(
  WidgetRef ref, {
  required PostGridController<MultiSearchPost> controller,
  required int index,
  required String? thumbnailUrl,
}) {
  ref.router.push(
    '/multi_search/details',
    extra: (controller: controller, index: index, thumbnailUrl: thumbnailUrl),
  );
}
