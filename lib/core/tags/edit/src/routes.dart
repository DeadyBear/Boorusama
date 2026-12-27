// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../configs/config/types.dart';
import '../../../posts/post/types.dart';
import '../../../router.dart';
import 'tag_edit_page.dart';

const kTagEditPath = '/tag_edit';

typedef TagEditTarget = ({BooruConfigAuth config, Post post});

final tagEditRoutes = GoRoute(
  path: 'tag_edit',
  name: kTagEditPath,
  pageBuilder: genericMobilePageBuilder(
    builder: (context, state) => switch (state.extra) {
      final TagEditTarget target => TagEditPage(
        config: target.config,
        post: target.post,
      ),
      _ => const InvalidPage(message: 'Invalid post'),
    },
  ),
);

void goToSiteTagEditPage(WidgetRef ref, BooruConfigAuth config, Post post) {
  ref.router.push(kTagEditPath, extra: (config: config, post: post));
}
