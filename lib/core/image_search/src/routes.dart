// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../router.dart';
import 'image_query.dart';
import 'image_search_page.dart';

const kImageSearchPath = '/image_search';

final imageSearchRoutes = GoRoute(
  path: 'image_search',
  name: kImageSearchPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (context, state) => ImageSearchPage(
      source: castOrNull<ImageSource>(state.extra),
    ),
  ),
);

void goToImageSearchPage(WidgetRef ref, {ImageSource? source}) {
  ref.router.push(kImageSearchPath, extra: source);
}
