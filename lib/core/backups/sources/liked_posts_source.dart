// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../foundation/info/package_info.dart';
import '../../cache/providers.dart';
import '../../posts/favorites/providers.dart';
import '../utils/json_handler.dart';
import '../widgets/backup_restore_tile.dart';
import 'json_source.dart';

const kLikedPostsBackupVersion = 1;

/// Remembered likes by account.
class LikedPostsBackupSource extends JsonBackupSource<Map<String, LikedPosts>> {
  LikedPostsBackupSource(Ref ref)
    : super(
        id: 'liked_posts',
        priority: 3,
        version: kLikedPostsBackupVersion,
        appVersion: ref.read(appVersionProvider),
        dataGetter: () async => {
          for (final account in likesAccountsIn(
            ref.read(miscDataStoreProvider),
          ))
            account: ref.read(likedPostsProvider(account)),
        },
        // Keeps what is remembered already.
        executor: (data, _) async {
          for (final MapEntry(key: account, value: liked) in data.entries) {
            await ref.read(likedPostsProvider(account).notifier).merge(liked);
          }
          ref.invalidate(favoritesProvider);
        },
        handler: SingleHandler<Map<String, LikedPosts>>(
          parser: (json) => {
            for (final MapEntry(key: account, value: liked) in json.entries)
              account:
                  LikedPosts.fromJson(liked) ??
                  (throw const FormatException('Not a list of likes')),
          },
          encoder: (data) => {
            for (final MapEntry(key: account, value: liked) in data.entries)
              account: liked.toJson(),
          },
        ),
        ref: ref,
      );

  @override
  String get displayName => 'Remembered likes';

  @override
  Widget buildTile(BuildContext context) => DefaultBackupTile(
    source: this,
    title: displayName,
    icon: KurumiIcons.favorite.data,
  );
}
