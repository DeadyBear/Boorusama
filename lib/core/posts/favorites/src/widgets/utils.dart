// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../configs/auth/types.dart';
import '../../../../configs/config/providers.dart';
import '../../../post/types.dart';
import '../providers/favorites_notifier.dart';

extension FavX on WidgetRef {
  void toggleFavorite(Post post) {
    guardLogin(this, () async {
      final config = readConfigAuth;
      final notifier = read(favoritesProvider(config).notifier);
      final isFaved = read(favoriteProvider((config, post.id)));
      if (isFaved) {
        await notifier.remove(post.id);
        if (context.mounted) {
          showSuccessSnackBar(
            context,
            'Removed from favorites',
          );
        }
      } else {
        await notifier.addPost(post);
        if (context.mounted) {
          showSuccessSnackBar(
            context,
            'Added to favorites',
          );
        }
      }
    });
  }
}
