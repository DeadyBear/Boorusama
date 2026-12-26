// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../providers/settings_notifier.dart';
import '../providers/settings_provider.dart';

/// Turns liking posts when they are bookmarked on or off.
class FavoriteOnBookmarkTile extends ConsumerWidget {
  const FavoriteOnBookmarkTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.settings.favorite_on_bookmark;

    return KurumiSwitchListTile(
      title: Text(t.title),
      subtitle: Text(t.description),
      value: ref.watch(settingsProvider.select((e) => e.favoriteOnBookmark)),
      onChanged: (value) => unawaited(
        ref
            .read(settingsNotifierProvider.notifier)
            .updateWith((e) => e.copyWith(favoriteOnBookmark: value)),
      ),
    );
  }
}
